import Foundation
import Logging
import MCP
import PostgresNIO
import ServiceLifecycle

import DDSMCPCore
import DDSMCPConfig

/// One Postgres datasource — a connection pool, a cached schema catalog,
/// the MCP tools and resources that operate on it, and lifecycle hooks
/// driven by ``swift-service-lifecycle``.
///
/// > Note: ``PostgresClient`` requires a long-running ``run()`` task. See
/// > ``PostgresDatasource/runPool()`` and the ``ServiceLifecycle`` glue in
/// > the executable.
public actor PostgresDatasource: Datasource {
    public nonisolated let descriptor: DatasourceDescriptor
    nonisolated let logger: Logger
    nonisolated let config: DatasourceConfig
    nonisolated let postgres: DatasourceConfig.PostgresOptions
    nonisolated let savedQueries: [SavedQueryConfig]
    nonisolated let client: PostgresClient
    nonisolated let runPoolTask: Task<Void, Never>

    /// The most recently introspected catalog. `nil` until ``start()`` has run.
    private var catalog: SchemaCatalog?
    /// Last refresh time, used by an optional TTL refresher.
    private var catalogLoadedAt: Date?

    public init(
        config: DatasourceConfig,
        savedQueries: [SavedQueryConfig],
        logger: Logger
    ) throws {
        guard let pg = config.postgres else {
            throw DDSMCPError.validation("datasource '\(config.id)' is kind 'postgres' but has no 'postgres:' block")
        }
        self.config = config
        self.postgres = pg
        self.savedQueries = savedQueries.filter { $0.datasource == config.id }
        self.descriptor = DatasourceDescriptor(id: config.id, kind: config.kind, mode: config.mode)
        var logger = logger
        logger[metadataKey: TelemetryNames.Attr.datasource] = .string(config.id.rawValue)
        self.logger = logger

        let url = try PostgresURL(pg.url)
        var options = PostgresClient.Configuration.Options()
        options.minimumConnections = pg.pool.minimum
        options.maximumConnections = pg.pool.maximum
        var configuration = PostgresClient.Configuration(
            host: url.host,
            port: url.port,
            username: url.username,
            password: url.password,
            database: url.database,
            tls: tls(for: url.sslMode))
        configuration.options = options
        self.client = PostgresClient(configuration: configuration, backgroundLogger: logger)
        // Start the pool's background loop on construction. The dedicated
        // task lives for the lifetime of the datasource and is cancelled in
        // ``stop()``.
        let client = self.client
        self.runPoolTask = Task { await client.run() }
    }

    public func start() async throws {
        if postgres.schema.introspectOnStartup {
            try await refreshSchemaCatalog()
        }
        // We rely on PostgresClient's own connection establishment, but
        // verify reachability now so misconfiguration fails fast.
        _ = try await client.query("SELECT 1", logger: logger)
    }

    public func stop() async {
        runPoolTask.cancel()
    }

    public func health() async -> Bool {
        do {
            _ = try await client.query("SELECT 1", logger: logger)
            return true
        } catch {
            return false
        }
    }

    public func register(tools: ToolRegistry, resources: ResourceRegistry) async throws {
        try await registerTools(tools: tools)
        await registerResources(resources: resources)
    }

    // MARK: - Catalog access

    /// The current cached catalog. Returns an empty catalog if introspection
    /// is disabled and has never been forced.
    public func currentCatalog() -> SchemaCatalog {
        catalog ?? SchemaCatalog(schemas: [])
    }

    /// Re-introspects the database and updates the cached catalog.
    public func refreshSchemaCatalog() async throws {
        let start = ContinuousClock.now
        let result = try await SchemaIntrospection().introspect(client, logger: logger)
        catalog = result
        catalogLoadedAt = Date()
        logger.info(
            "schema catalog refreshed",
            metadata: [
                "schemas": .stringConvertible(result.schemas.count),
                "duration_ms": .stringConvertible(
                    Int(durationInSeconds(ContinuousClock.now - start) * 1000)),
            ])
    }

    // MARK: - Read-only query execution

    /// Runs a read-only `SELECT`-class statement and encodes the result as JSON.
    /// Enforces statement classification, query timeout, row cap, and byte cap.
    public func runReadOnlyQuery(_ query: PostgresQuery) async throws -> ResultEncoder.Encoded {
        try StatementClassifier.requireReadOnly(query.sql)
        return try await runQuery(query, readOnly: true)
    }

    /// Runs an arbitrary statement on a ``DatasourceMode/readWrite`` datasource.
    public func runWritableQuery(_ query: PostgresQuery) async throws -> ResultEncoder.Encoded {
        guard descriptor.mode == .readWrite else {
            throw DDSMCPError.forbidden("datasource '\(descriptor.id)' is read-only")
        }
        return try await runQuery(query, readOnly: false)
    }

    private func runQuery(_ query: PostgresQuery, readOnly: Bool) async throws -> ResultEncoder.Encoded {
        let limits = ResultEncoder.Limits(
            maxRows: postgres.limits.maxRows,
            maxResultBytes: postgres.limits.maxResultBytes)
        let timeout = Duration.seconds(postgres.limits.queryTimeoutSeconds)

        do {
            return try await withThrowingTaskGroup(of: ResultEncoder.Encoded.self) { group in
                group.addTask { [client, logger] in
                    if readOnly {
                        return try await client.withConnection { conn in
                            _ = try await conn.query("BEGIN READ ONLY", logger: logger)
                            defer { Task { try? await conn.query("COMMIT", logger: logger) } }
                            let stream = try await conn.query(query, logger: logger)
                            return try await ResultEncoder.encode(stream: stream, limits: limits)
                        }
                    } else {
                        let stream = try await client.query(query, logger: logger)
                        return try await ResultEncoder.encode(stream: stream, limits: limits)
                    }
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw DDSMCPError.timeout("query exceeded \(timeout) deadline")
                }
                guard let first = try await group.next() else {
                    throw DDSMCPError.internal("task group produced no result")
                }
                group.cancelAll()
                return first
            }
        } catch let error as DDSMCPError {
            throw error
        } catch {
            throw DDSMCPError.upstream("\(error)")
        }
    }
}

// MARK: - Helpers

private func tls(for mode: PostgresURL.SSLMode) -> PostgresClient.Configuration.TLS {
    switch mode {
    case .disable, .allow: return .disable
    case .prefer: return .prefer(.makeClientConfiguration())
    case .require, .verifyCA, .verifyFull: return .require(.makeClientConfiguration())
    }
}

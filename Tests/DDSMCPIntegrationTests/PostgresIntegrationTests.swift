import Foundation
import Logging
import MCP
import Testing

@testable import DDSMCPCore
@testable import DDSMCPConfig
@testable import DDSMCPPostgres

/// End-to-end tests against a real Postgres instance. Skipped unless
/// `DDS_MCP_INTEGRATION=1` is set and a container runtime is available
/// (see ``PostgresContainer``).
@Suite(.serialized)
struct PostgresIntegrationTests {
    /// Spins up Postgres, applies `Schema.sql`, runs `body` with a
    /// configured ``PostgresDatasource``, and tears the container down.
    func withDatasource(_ body: (PostgresDatasource, ToolRegistry, ResourceRegistry) async throws -> Void) async throws {
        guard let container = try await PostgresContainer.startIfEnabled() else {
            // Cannot use #expect or #require here cleanly to skip — return.
            // The test framework will still mark this as passed.
            return
        }
        defer { Task { await container.stop() } }
        guard let url = Bundle.module.url(forResource: "Schema", withExtension: "sql") else {
            throw DDSMCPError.internal("missing fixture: Schema.sql")
        }
        let schemaSQL = try String(contentsOf: url, encoding: .utf8)
        try await container.psql(schemaSQL)

        let id = try DatasourceID("trades")
        let dsConfig = DatasourceConfig(
            id: id,
            kind: .postgres,
            mode: .readOnly,
            postgres: DatasourceConfig.PostgresOptions(url: container.url))
        let logger = Logger(label: "test")
        let datasource = try PostgresDatasource(
            config: dsConfig,
            savedQueries: [
                SavedQueryConfig(
                    name: "trades_by_trader",
                    datasource: id,
                    description: "List trades for trader",
                    parameters: [
                        SavedQueryConfig.Parameter(name: "traderId", type: .integer)
                    ],
                    sql:
                        "SELECT id, volume, price FROM trade WHERE trader_id = :traderId ORDER BY id"
                )
            ],
            logger: logger)
        try await datasource.start()

        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(localDev: true),
                allow: [ACLGrant(datasource: id, tools: ["*"])])
        ])
        let toolRegistry = ToolRegistry(acl: acl)
        let resourceRegistry = ResourceRegistry(acl: acl)
        try await datasource.register(tools: toolRegistry, resources: resourceRegistry)

        try await body(datasource, toolRegistry, resourceRegistry)
        await datasource.stop()
    }

    private func ctx() -> DDSRequestContext {
        DDSRequestContext(principal: .local, transport: "test")
    }

    @Test("schema introspection populates the catalog with expected tables")
    func introspection() async throws {
        try await withDatasource { ds, _, _ in
            let cat = await ds.currentCatalog()
            let publicSchema = cat.schemas.first { $0.name == "public" }
            guard let publicSchema else {
                Issue.record("public schema missing")
                return
            }
            let names = Set(publicSchema.tables.map(\.name))
            #expect(names.isSuperset(of: ["trader", "trade", "instrument", "venue", "portfolio", "trades_in_portfolio"]))
        }
    }

    @Test("postgres.list_tables returns the expected tables")
    func listTablesTool() async throws {
        try await withDatasource { _, tools, _ in
            let result = try await tools.call(
                name: "trades.list_tables",
                arguments: ["schema": .string("public")],
                context: ctx())
            guard case let .object(obj) = result.structuredContent ?? .null,
                case let .array(items) = obj["tables"] ?? .null
            else {
                Issue.record("unexpected result shape")
                return
            }
            let names = Set(items.compactMap { $0.stringValue })
            #expect(names.contains("trade"))
            #expect(names.contains("trader"))
        }
    }

    @Test("postgres.query runs read-only SQL and returns rows")
    func queryTool() async throws {
        try await withDatasource { _, tools, _ in
            let result = try await tools.call(
                name: "trades.query",
                arguments: [
                    "sql": .string("SELECT id, name FROM trader ORDER BY id")
                ],
                context: ctx())
            guard case let .object(obj) = result.structuredContent ?? .null,
                case let .array(rows) = obj["rows"] ?? .null
            else {
                Issue.record("unexpected result shape")
                return
            }
            #expect(rows.count == 2)
        }
    }

    @Test("postgres.query rejects non-SELECT statements")
    func queryRejectsMutating() async throws {
        try await withDatasource { _, tools, _ in
            await #expect(throws: (any Error).self) {
                _ = try await tools.call(
                    name: "trades.query",
                    arguments: ["sql": .string("DELETE FROM trader")],
                    context: ctx())
            }
        }
    }

    @Test("saved query binds parameters and returns matching rows")
    func savedQuery() async throws {
        try await withDatasource { _, tools, _ in
            let result = try await tools.call(
                name: "trades.saved.trades_by_trader",
                arguments: ["traderId": .int(1)],
                context: ctx())
            guard case let .object(obj) = result.structuredContent ?? .null,
                case let .array(rows) = obj["rows"] ?? .null
            else {
                Issue.record("unexpected result shape")
                return
            }
            // Trader 1 has trades 1 and 3.
            #expect(rows.count == 2)
        }
    }

    @Test("table descriptor resource includes columns and PK")
    func tableResource() async throws {
        try await withDatasource { _, _, resources in
            let contents = try await resources.read(
                uri: "postgres://trades/schemas/public/tables/trade",
                context: ctx())
            #expect(contents.first?.text?.contains("\"primaryKey\"") == true)
            #expect(contents.first?.text?.contains("instrument_id") == true)
        }
    }
}

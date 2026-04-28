import ArgumentParser
import AsyncHTTPClient
import Foundation
import Logging
import MCP
import OTel
import ServiceLifecycle

import DDSMCPConfig
import DDSMCPCore
import DDSMCPPostgres
import DDSMCPServer

struct Serve: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "serve",
        abstract: "Run the MCP server.")

    @Option(name: .shortAndLong, help: "Path to the YAML configuration file.")
    var config: String

    @Option(help: "Log level (trace, debug, info, notice, warning, error, critical).")
    var logLevel: String = "info"

    func run() async throws {
        // Bootstrap a base logger before OTel takes over the LoggingSystem.
        var logger = Logger(label: "dds-mcp")
        if let level = Logger.Level(rawValue: logLevel) {
            logger.logLevel = level
        }

        // 1. Load + validate config.
        let cfg = try ConfigLoader().load(path: config)

        // 2. Bootstrap OTel as a service. Three signals on or off according
        //    to environment variables; OTel honours OTEL_SDK_DISABLED etc.
        var otelCfg = OTel.Configuration.default
        otelCfg.serviceName = cfg.telemetry.serviceName
        otelCfg.traces.exporter = .otlp
        otelCfg.traces.otlpExporter.endpoint = cfg.telemetry.otlp.endpoint
        otelCfg.traces.otlpExporter.protocol =
            cfg.telemetry.otlp.wire == .grpc ? .grpc : .httpProtobuf
        otelCfg.metrics.exporter = .otlp
        otelCfg.metrics.otlpExporter.endpoint = cfg.telemetry.otlp.endpoint
        otelCfg.metrics.otlpExporter.protocol =
            cfg.telemetry.otlp.wire == .grpc ? .grpc : .httpProtobuf
        otelCfg.logs.exporter = .otlp
        otelCfg.logs.otlpExporter.endpoint = cfg.telemetry.otlp.endpoint
        otelCfg.logs.otlpExporter.protocol =
            cfg.telemetry.otlp.wire == .grpc ? .grpc : .httpProtobuf
        let otelService = try OTel.bootstrap(configuration: otelCfg)

        // 3. Datasources.
        var datasources: [any Datasource] = []
        for ds in cfg.datasources {
            switch ds.kind {
            case .postgres:
                let pg = try PostgresDatasource(
                    config: ds, savedQueries: cfg.savedQueries, logger: logger)
                datasources.append(pg)
            }
        }

        // 4. Registries.
        let acl = ACL(rules: cfg.acl)
        let toolRegistry = ToolRegistry(acl: acl)
        let resourceRegistry = ResourceRegistry(acl: acl)

        // 5. Build the MCP Server actor and register handlers.
        let mcpServer = Server(
            name: "dds-mcp",
            version: "0.0.1",
            capabilities: .init(
                resources: .init(subscribe: false, listChanged: false),
                tools: .init(listChanged: false)))
        await MCPServerSetup.register(
            server: mcpServer,
            tools: toolRegistry,
            resources: resourceRegistry,
            logger: logger)

        // 6. Wire datasource lifecycle as a Service.
        let datasourceService = DatasourceLifecycleService(
            datasources: datasources,
            tools: toolRegistry,
            resources: resourceRegistry,
            logger: logger)

        // 7. Build the chosen transport service.
        let transportService: any Service
        let httpClient = HTTPClient(eventLoopGroupProvider: .singleton)
        switch cfg.server.transport {
        case .http:
            guard let http = cfg.server.http else {
                throw DDSMCPError.validation("server.http required when transport is 'http'")
            }
            let oauth: OAuthValidator?
            if cfg.oauth.enabled {
                let jwksURL =
                    cfg.oauth.jwksURL
                    ?? "\(cfg.oauth.issuerURL.trimmingTrailingSlash)/.well-known/jwks.json"
                guard let url = URL(string: jwksURL) else {
                    throw DDSMCPError.validation("invalid JWKS URL: \(jwksURL)")
                }
                let cache = JWKSCache(
                    configuration: .init(
                        jwksURL: url,
                        refreshTTL: .seconds(cfg.oauth.jwksRefreshSeconds)),
                    httpClient: httpClient,
                    logger: logger)
                oauth = OAuthValidator(config: cfg.oauth, cache: cache, logger: logger)
            } else {
                oauth = nil
            }

            let metadata = OAuthProtectedResourceMetadata(
                resource: http.publicURL,
                authorizationServers: [cfg.oauth.issuerURL],
                scopesSupported: cfg.oauth.requiredScopes.sorted())
            let transport = StatefulHTTPServerTransport(logger: logger)
            transportService = HTTPMCPService(
                .init(
                    server: mcpServer,
                    transport: transport,
                    oauth: oauth,
                    metadata: metadata,
                    resourceMetadataURL:
                        "\(http.publicURL.trimmingTrailingSlash)/.well-known/oauth-protected-resource",
                    httpConfig: http,
                    logger: logger,
                    healthCheck: { true },
                    readyCheck: { [datasources] in
                        for ds in datasources where !(await ds.health()) { return false }
                        return true
                    }))
        case .stdio:
            transportService = StdioMCPService(
                server: mcpServer,
                transport: StdioTransport(logger: logger),
                logger: logger)
        }

        // 8. Run everything.
        let serviceGroup = ServiceGroup(
            services: [otelService, datasourceService, transportService],
            gracefulShutdownSignals: [.sigterm, .sigint],
            logger: logger)
        try await serviceGroup.run()
        try? await httpClient.shutdown()
    }
}

extension String {
    fileprivate var trimmingTrailingSlash: String {
        hasSuffix("/") ? String(dropLast()) : self
    }
}

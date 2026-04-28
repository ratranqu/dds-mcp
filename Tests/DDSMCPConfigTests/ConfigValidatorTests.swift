import Testing

@testable import DDSMCPConfig
@testable import DDSMCPCore

@Suite("ConfigValidator")
struct ConfigValidatorTests {
    private func id(_ raw: String) -> DatasourceID {
        // swift-format-ignore: NeverUseForceTry — test-only convenience.
        try! DatasourceID(raw)
    }

    private func minimalConfig() -> DDSMCPConfig {
        DDSMCPConfig(
            server: ServerConfig(
                transport: .http,
                http: ServerConfig.HTTP(publicURL: "https://x")),
            oauth: OAuthConfig(
                issuerURL: "https://idp.example",
                audience: "dds-mcp"),
            telemetry: TelemetryConfig(
                otlp: TelemetryConfig.OTLP(endpoint: "https://otel:4318")),
            datasources: [
                DatasourceConfig(
                    id: id("trades"),
                    kind: .postgres,
                    mode: .readOnly,
                    postgres: DatasourceConfig.PostgresOptions(url: "postgres://u@h/d"))
            ],
            acl: [
                ACLRule(
                    principal: PrincipalMatcher(localDev: true),
                    allow: [ACLGrant(datasource: id("trades"), tools: ["postgres.query"])])
            ]
        )
    }

    @Test("Minimal config validates")
    func minimalValidates() throws {
        try ConfigValidator().validate(minimalConfig())
    }

    @Test("HTTP transport requires server.http block")
    func httpRequiresHTTPBlock() {
        var c = minimalConfig()
        c.server.http = nil
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("HTTP transport requires OAuth")
    func httpRequiresOAuth() {
        var c = minimalConfig()
        c.oauth.enabled = false
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("Datasource list cannot be empty")
    func atLeastOneDatasource() {
        var c = minimalConfig()
        c.datasources = []
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("Duplicate datasource ID rejected")
    func duplicateDatasource() {
        var c = minimalConfig()
        c.datasources.append(c.datasources[0])
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("Postgres URL must use postgres:// scheme")
    func badPostgresURL() {
        var c = minimalConfig()
        c.datasources[0].postgres?.url = "mysql://x"
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("ACL referring to unknown datasource rejected")
    func aclUnknownDatasource() {
        var c = minimalConfig()
        c.acl = [
            ACLRule(
                principal: PrincipalMatcher(localDev: true),
                allow: [ACLGrant(datasource: id("nope"), tools: ["x"])])
        ]
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("Saved query referring to unknown datasource rejected")
    func savedQueryUnknownDatasource() {
        var c = minimalConfig()
        c.savedQueries = [
            SavedQueryConfig(
                name: "x",
                datasource: id("nope"),
                sql: "SELECT 1")
        ]
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("Saved query on read-only datasource must be SELECT-ish")
    func readOnlySavedQuery() {
        var c = minimalConfig()
        c.savedQueries = [
            SavedQueryConfig(
                name: "x",
                datasource: id("trades"),
                sql: "DELETE FROM trade WHERE id = 1")
        ]
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("Saved query placeholders must be declared")
    func undeclaredPlaceholder() {
        var c = minimalConfig()
        c.savedQueries = [
            SavedQueryConfig(
                name: "x",
                datasource: id("trades"),
                sql: "SELECT * FROM trade WHERE id = :missing")
        ]
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("Placeholders inside string literals are not extracted")
    func placeholderInsideStringLiteral() {
        let placeholders = ConfigValidator.extractPlaceholders(in: "SELECT ':notAParam', :real")
        #expect(placeholders == ["real"])
    }

    @Test("Placeholders inside comments are not extracted")
    func placeholderInsideComment() {
        let sql = """
            -- :nope
            SELECT * FROM t /* :alsoNope */ WHERE x = :real
            """
        let placeholders = ConfigValidator.extractPlaceholders(in: sql)
        #expect(placeholders == ["real"])
    }

    @Test("Sampling ratio must be in [0,1]")
    func samplingRange() {
        var c = minimalConfig()
        c.telemetry.sampling.ratio = 1.5
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }

    @Test("OAuth audience must be non-empty")
    func emptyAudience() {
        var c = minimalConfig()
        c.oauth.audience = ""
        #expect(throws: DDSMCPError.self) { try ConfigValidator().validate(c) }
    }
}

import Foundation
import Testing

@testable import DDSMCPConfig
@testable import DDSMCPCore

@Suite("ConfigLoader")
struct ConfigLoaderTests {
    private func loader(env: [String: String] = [:]) -> ConfigLoader {
        ConfigLoader(
            secretResolver: SecretResolver(
                environment: { env[$0] },
                fileReader: { _ in throw DDSMCPError.validation("no file reader in test") }
            )
        )
    }

    private func loadFixture(_ name: String) throws -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: "yaml", subdirectory: "Fixtures")
        else {
            throw DDSMCPError.validation("fixture not found: \(name)")
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("Loads valid fixture and resolves env vars")
    func loadsValidFixture() throws {
        let yaml = try loadFixture("valid")
        let env = ["TRADES_DB_URL": "postgres://u:p@db/trades"]
        let config = try loader(env: env).loadYAML(yaml)
        #expect(config.server.transport == .http)
        #expect(config.server.http?.port == 8080)
        #expect(config.oauth.audience == "dds-mcp")
        #expect(config.datasources.count == 1)
        #expect(config.datasources[0].id.rawValue == "trades")
        #expect(config.datasources[0].postgres?.url == "postgres://u:p@db/trades")
        #expect(config.acl.count == 2)
        #expect(config.savedQueries.count == 1)
        #expect(config.savedQueries[0].name == "trades_by_trader")
        #expect(config.savedQueries[0].parameters.count == 2)
    }

    @Test("Empty YAML rejected")
    func emptyYAML() {
        #expect(throws: DDSMCPError.self) {
            _ = try loader().loadYAML("")
        }
    }

    @Test("Invalid YAML rejected")
    func invalidYAML() {
        #expect(throws: DDSMCPError.self) {
            _ = try loader().loadYAML("server:\n  transport: http\n  bad indent")
        }
    }

    @Test("Missing env var fails validation, not at decode time")
    func missingEnv() throws {
        let yaml = try loadFixture("valid")
        // No env var provided.
        #expect(throws: DDSMCPError.self) {
            _ = try loader(env: [:]).loadYAML(yaml)
        }
    }
}

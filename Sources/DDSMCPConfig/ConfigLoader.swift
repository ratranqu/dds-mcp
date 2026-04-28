import Foundation
import Yams

import DDSMCPCore

/// Loads ``DDSMCPConfig`` from a YAML file with secret resolution and
/// post-load validation.
///
/// The pipeline is:
///
/// 1. Read the YAML file from disk.
/// 2. Walk the parsed YAML tree and resolve every string node through
///    ``SecretResolver`` (so `${env:...}` and `${file:...}` are expanded
///    *before* `Codable` decoding sees them).
/// 3. Decode into ``DDSMCPConfig`` via Yams' `YAMLDecoder`.
/// 4. Run ``ConfigValidator`` to catch cross-field problems (e.g. ACL rule
///    referencing an unknown datasource).
public struct ConfigLoader: Sendable {
    /// Secret resolver to use. Defaults to ``SecretResolver/live``.
    public let secretResolver: SecretResolver
    /// Validator. Defaults to a fresh ``ConfigValidator``.
    public let validator: ConfigValidator

    public init(
        secretResolver: SecretResolver = .live,
        validator: ConfigValidator = ConfigValidator()
    ) {
        self.secretResolver = secretResolver
        self.validator = validator
    }

    /// Loads and validates the config file at `path`.
    public func load(path: String) throws -> DDSMCPConfig {
        let url = URL(fileURLWithPath: path)
        let raw: String
        do {
            raw = try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw DDSMCPError.validation("could not read config file '\(path)': \(error)")
        }
        return try loadYAML(raw)
    }

    /// Loads and validates the config from an in-memory YAML string.
    public func loadYAML(_ yaml: String) throws -> DDSMCPConfig {
        let parsed: Any
        do {
            guard let v = try Yams.load(yaml: yaml) else {
                throw DDSMCPError.validation("config YAML is empty")
            }
            parsed = v
        } catch let error as DDSMCPError {
            throw error
        } catch {
            throw DDSMCPError.validation("invalid YAML: \(error)")
        }

        let resolved = try resolveSecrets(in: parsed)
        let resolvedYAML: String
        do {
            resolvedYAML = try Yams.dump(object: resolved)
        } catch {
            throw DDSMCPError.internal("could not re-emit YAML after secret resolution: \(error)")
        }
        let decoder = YAMLDecoder()
        let config: DDSMCPConfig
        do {
            config = try decoder.decode(DDSMCPConfig.self, from: resolvedYAML)
        } catch {
            throw DDSMCPError.validation("config decoding failed: \(error)")
        }
        try validator.validate(config)
        return config
    }

    /// Walks `value` recursively and resolves every string leaf via
    /// ``SecretResolver``.
    private func resolveSecrets(in value: Any) throws -> Any {
        switch value {
        case let s as String:
            return try secretResolver.resolve(s)
        case let dict as [AnyHashable: Any]:
            var out: [AnyHashable: Any] = [:]
            for (k, v) in dict {
                out[k] = try resolveSecrets(in: v)
            }
            return out
        case let arr as [Any]:
            return try arr.map { try resolveSecrets(in: $0) }
        default:
            return value
        }
    }
}

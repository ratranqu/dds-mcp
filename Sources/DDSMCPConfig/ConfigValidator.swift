import Foundation

import DDSMCPCore

/// Cross-field configuration validator. Run after Codable decoding.
///
/// The validator's responsibility is to surface mistakes that the type
/// system can't catch — referential integrity, valid ranges, and
/// transport/auth invariants. Single-field checks (regex, enum) are the
/// type system's job.
public struct ConfigValidator: Sendable {
    public init() {}

    /// Validates `config`. Throws ``DDSMCPError/validation(_:)`` on the first
    /// problem found.
    public func validate(_ config: DDSMCPConfig) throws {
        try validateServer(config.server)
        try validateOAuth(config.oauth, transport: config.server.transport)
        try validateTelemetry(config.telemetry)
        try validateDatasources(config.datasources)
        try validateACL(config.acl, datasources: config.datasources)
        try validateSavedQueries(config.savedQueries, datasources: config.datasources)
    }

    private func validateServer(_ server: ServerConfig) throws {
        switch server.transport {
        case .http:
            guard let http = server.http else {
                throw DDSMCPError.validation("server.http is required when transport is 'http'")
            }
            guard (1...65_535).contains(http.port) else {
                throw DDSMCPError.validation("server.http.port \(http.port) is out of range")
            }
            guard !http.publicURL.isEmpty else {
                throw DDSMCPError.validation("server.http.publicURL must not be empty")
            }
        case .stdio:
            break
        }
    }

    private func validateOAuth(_ oauth: OAuthConfig, transport: ServerConfig.Transport) throws {
        if oauth.enabled {
            guard !oauth.issuerURL.isEmpty else {
                throw DDSMCPError.validation("oauth.issuerURL must not be empty when oauth.enabled = true")
            }
            guard !oauth.audience.isEmpty else {
                throw DDSMCPError.validation("oauth.audience must not be empty when oauth.enabled = true")
            }
            guard oauth.jwksRefreshSeconds > 0 else {
                throw DDSMCPError.validation("oauth.jwksRefreshSeconds must be > 0")
            }
        } else if transport == .http {
            throw DDSMCPError.validation(
                "oauth.enabled must be true for the http transport (no other auth modes are supported)")
        }
    }

    private func validateTelemetry(_ telemetry: TelemetryConfig) throws {
        guard !telemetry.serviceName.isEmpty else {
            throw DDSMCPError.validation("telemetry.serviceName must not be empty")
        }
        guard !telemetry.otlp.endpoint.isEmpty else {
            throw DDSMCPError.validation("telemetry.otlp.endpoint must not be empty")
        }
        guard (0...1).contains(telemetry.sampling.ratio) else {
            throw DDSMCPError.validation("telemetry.sampling.ratio must be in [0, 1]")
        }
    }

    private func validateDatasources(_ datasources: [DatasourceConfig]) throws {
        guard !datasources.isEmpty else {
            throw DDSMCPError.validation("at least one datasource must be configured")
        }
        var seen = Set<DatasourceID>()
        for ds in datasources {
            guard seen.insert(ds.id).inserted else {
                throw DDSMCPError.validation("duplicate datasource id: '\(ds.id)'")
            }
            switch ds.kind {
            case .postgres:
                guard let pg = ds.postgres else {
                    throw DDSMCPError.validation(
                        "datasource '\(ds.id)' is kind 'postgres' but has no 'postgres:' block")
                }
                guard pg.url.hasPrefix("postgres://") || pg.url.hasPrefix("postgresql://") else {
                    throw DDSMCPError.validation(
                        "datasource '\(ds.id)': postgres.url must start with postgres:// or postgresql://")
                }
                guard pg.pool.minimum >= 0, pg.pool.maximum >= 1, pg.pool.minimum <= pg.pool.maximum
                else {
                    throw DDSMCPError.validation(
                        "datasource '\(ds.id)': pool sizing is invalid (\(pg.pool.minimum)..\(pg.pool.maximum))")
                }
                guard pg.limits.queryTimeoutSeconds > 0 else {
                    throw DDSMCPError.validation(
                        "datasource '\(ds.id)': limits.queryTimeoutSeconds must be > 0")
                }
                guard pg.limits.maxRows > 0 else {
                    throw DDSMCPError.validation(
                        "datasource '\(ds.id)': limits.maxRows must be > 0")
                }
                guard pg.limits.maxResultBytes > 0 else {
                    throw DDSMCPError.validation(
                        "datasource '\(ds.id)': limits.maxResultBytes must be > 0")
                }
                guard pg.schema.refreshTTLSeconds >= 0 else {
                    throw DDSMCPError.validation(
                        "datasource '\(ds.id)': schema.refreshTTLSeconds must be >= 0")
                }
            }
        }
    }

    private func validateACL(_ rules: [ACLRule], datasources: [DatasourceConfig]) throws {
        let known = Set(datasources.map(\.id))
        for (index, rule) in rules.enumerated() {
            for grant in rule.allow {
                guard known.contains(grant.datasource) else {
                    throw DDSMCPError.validation(
                        "acl[\(index)] references unknown datasource '\(grant.datasource)'")
                }
                guard !grant.tools.isEmpty else {
                    throw DDSMCPError.validation(
                        "acl[\(index)] grant on '\(grant.datasource)' has empty tools list")
                }
            }
        }
    }

    private func validateSavedQueries(
        _ queries: [SavedQueryConfig],
        datasources: [DatasourceConfig]
    ) throws {
        let knownByID = Dictionary(uniqueKeysWithValues: datasources.map { ($0.id, $0) })
        var seen = Set<String>()
        for q in queries {
            guard seen.insert(q.name).inserted else {
                throw DDSMCPError.validation("duplicate savedQuery name: '\(q.name)'")
            }
            guard let ds = knownByID[q.datasource] else {
                throw DDSMCPError.validation(
                    "savedQuery '\(q.name)' references unknown datasource '\(q.datasource)'")
            }
            // Saved queries are SELECT-only when their datasource is read-only;
            // we sniff the leading keyword as a cheap belt-and-braces check.
            // Full statement classification happens at execution time inside
            // DDSMCPPostgres.
            let trimmed = q.sql.trimmingCharacters(in: .whitespacesAndNewlines)
            if ds.mode == .readOnly {
                let firstWord = trimmed.split(whereSeparator: \.isWhitespace).first?.uppercased() ?? ""
                let allowed: Set<String> = ["SELECT", "WITH", "EXPLAIN", "SHOW", "VALUES"]
                guard allowed.contains(firstWord) else {
                    throw DDSMCPError.validation(
                        "savedQuery '\(q.name)' targets read-only datasource '\(q.datasource)' "
                            + "but does not begin with a read-only keyword (got '\(firstWord)')")
                }
            }
            // Validate parameter names + that placeholders in SQL are declared.
            var declared = Set<String>()
            for p in q.parameters {
                guard !declared.contains(p.name) else {
                    throw DDSMCPError.validation(
                        "savedQuery '\(q.name)': duplicate parameter '\(p.name)'")
                }
                guard p.name.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil
                else {
                    throw DDSMCPError.validation(
                        "savedQuery '\(q.name)': parameter name '\(p.name)' is not a valid identifier")
                }
                declared.insert(p.name)
            }
            for placeholder in Self.extractPlaceholders(in: q.sql) {
                guard declared.contains(placeholder) else {
                    throw DDSMCPError.validation(
                        "savedQuery '\(q.name)' uses :\(placeholder) but did not declare it")
                }
            }
        }
    }

    /// Extracts `:name` placeholders from a SQL string. Skips occurrences
    /// inside single-quoted strings and `--`/`/* */` comments to avoid
    /// false positives.
    static func extractPlaceholders(in sql: String) -> Set<String> {
        var result = Set<String>()
        var i = sql.startIndex
        var inSingle = false
        var inLineComment = false
        var inBlockComment = false
        while i < sql.endIndex {
            let c = sql[i]
            if inLineComment {
                if c == "\n" { inLineComment = false }
                i = sql.index(after: i)
                continue
            }
            if inBlockComment {
                if c == "*", let next = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex),
                    next < sql.endIndex, sql[next] == "/"
                {
                    inBlockComment = false
                    i = sql.index(after: next)
                } else {
                    i = sql.index(after: i)
                }
                continue
            }
            if inSingle {
                if c == "'" { inSingle = false }
                i = sql.index(after: i)
                continue
            }
            if c == "'" {
                inSingle = true
                i = sql.index(after: i)
                continue
            }
            if c == "-", let next = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex),
                next < sql.endIndex, sql[next] == "-"
            {
                inLineComment = true
                i = sql.index(after: next)
                continue
            }
            if c == "/", let next = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex),
                next < sql.endIndex, sql[next] == "*"
            {
                inBlockComment = true
                i = sql.index(after: next)
                continue
            }
            if c == ":" {
                let identStart = sql.index(after: i)
                guard identStart < sql.endIndex, sql[identStart].isIdentifierStart else {
                    i = sql.index(after: i)
                    continue
                }
                var j = identStart
                while j < sql.endIndex, sql[j].isIdentifierContinue {
                    j = sql.index(after: j)
                }
                result.insert(String(sql[identStart..<j]))
                i = j
                continue
            }
            i = sql.index(after: i)
        }
        return result
    }
}

extension Character {
    fileprivate var isIdentifierStart: Bool { isLetter || self == "_" }
    fileprivate var isIdentifierContinue: Bool { isLetter || isNumber || self == "_" }
}

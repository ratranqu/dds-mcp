import Foundation

import DDSMCPCore

/// Parsed Postgres connection URL.
///
/// Accepts both `postgres://` and `postgresql://` schemes. The Postgres URL
/// grammar is documented at
/// <https://www.postgresql.org/docs/current/libpq-connect.html#LIBPQ-CONNSTRING>.
public struct PostgresURL: Sendable, Equatable {
    public let host: String
    public let port: Int
    public let username: String
    public let password: String?
    public let database: String?
    public let sslMode: SSLMode

    /// Subset of libpq's `sslmode` query parameter that the server understands.
    public enum SSLMode: String, Sendable, Equatable {
        case disable
        case allow
        case prefer
        case require
        case verifyCA = "verify-ca"
        case verifyFull = "verify-full"
    }

    /// Parses a `postgres://` (or `postgresql://`) URL.
    public init(_ raw: String) throws {
        guard
            let comps = URLComponents(string: raw),
            let scheme = comps.scheme?.lowercased(),
            scheme == "postgres" || scheme == "postgresql"
        else {
            throw DDSMCPError.validation(
                "invalid Postgres URL: '\(raw)' (must start with postgres:// or postgresql://)")
        }
        guard let host = comps.host, !host.isEmpty else {
            throw DDSMCPError.validation("invalid Postgres URL: missing host in '\(raw)'")
        }
        let port = comps.port ?? 5432
        let username =
            comps.user.map(decodePercent)
            ?? "postgres"
        let password = comps.password.map(decodePercent)
        let path = comps.path
        let database = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let dbName = database.isEmpty ? nil : decodePercent(database)

        var sslMode: SSLMode = .prefer
        for item in comps.queryItems ?? [] {
            if item.name.lowercased() == "sslmode", let v = item.value,
                let mode = SSLMode(rawValue: v.lowercased())
            {
                sslMode = mode
            }
        }

        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.database = dbName
        self.sslMode = sslMode
    }
}

/// Percent-decodes a URL component, returning the original string on failure.
private func decodePercent(_ s: String) -> String {
    s.removingPercentEncoding ?? s
}

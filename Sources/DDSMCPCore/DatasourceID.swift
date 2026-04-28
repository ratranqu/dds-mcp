import Foundation

/// Stable, human-meaningful identifier for a configured datasource.
///
/// Identifiers are validated at config load time. They appear in:
///
/// - tool argument schemas (the caller passes a ``DatasourceID`` to select a target),
/// - resource URIs (e.g. `postgres://{datasource}/schemas/{schema}/tables/{table}`),
/// - ACL rules (allowed datasources are matched by ID),
/// - telemetry attributes (`dds_mcp.datasource.id`).
///
/// Two ``DatasourceID`` values are equal iff their string forms are byte-identical.
public struct DatasourceID: Hashable, Sendable, Codable, CustomStringConvertible {
    /// Permitted character class: letters, digits, underscore, and dash.
    /// IDs must start with a letter and be 1..64 characters long.
    public static let pattern = #"^[A-Za-z][A-Za-z0-9_-]{0,63}$"#

    /// The underlying string form of the identifier.
    public let rawValue: String

    public var description: String { rawValue }

    /// Creates a datasource identifier, validating that the input matches ``pattern``.
    /// - Parameter rawValue: The candidate identifier string.
    /// - Throws: ``DDSMCPError/validation(_:)`` if the input is malformed.
    public init(_ rawValue: String) throws {
        guard rawValue.range(of: Self.pattern, options: .regularExpression) != nil else {
            throw DDSMCPError.validation(
                "invalid datasource id '\(rawValue)' — must match \(Self.pattern)")
        }
        self.rawValue = rawValue
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        try self.init(raw)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

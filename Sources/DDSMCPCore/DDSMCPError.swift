/// The canonical error type for the dds-mcp server.
///
/// Cases are roughly aligned with HTTP status code semantics, and each case
/// carries a human-readable message. Errors are surfaced to MCP clients via
/// the SDK's ``MCPError`` mapping; the mapping is provided in `DDSMCPServer`.
public enum DDSMCPError: Error, Equatable, Sendable {
    /// The caller is not authenticated, or their token failed validation.
    case unauthorized(String)
    /// The caller is authenticated, but is not permitted to perform this action.
    case forbidden(String)
    /// The requested entity (datasource, tool, resource, …) does not exist.
    case notFound(String)
    /// The request is structurally invalid (bad arguments, malformed id, …).
    case validation(String)
    /// The operation took longer than the configured deadline.
    case timeout(String)
    /// The result exceeded a configured limit (rows, bytes, …).
    case limitExceeded(String)
    /// An upstream datasource reported an error.
    case upstream(String)
    /// An internal invariant was violated. These are bugs.
    case `internal`(String)
}

extension DDSMCPError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .unauthorized(let m): "unauthorized: \(m)"
        case .forbidden(let m): "forbidden: \(m)"
        case .notFound(let m): "not found: \(m)"
        case .validation(let m): "validation: \(m)"
        case .timeout(let m): "timeout: \(m)"
        case .limitExceeded(let m): "limit exceeded: \(m)"
        case .upstream(let m): "upstream: \(m)"
        case .internal(let m): "internal: \(m)"
        }
    }
}

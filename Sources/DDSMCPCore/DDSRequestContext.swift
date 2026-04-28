import ServiceContextModule

/// Per-request context carried via `swift-distributed-tracing`'s
/// ``ServiceContext``. Tool and resource handlers receive this context so
/// they can:
///
/// - run ACL checks against the originating principal,
/// - propagate cancellation via the deadline,
/// - emit telemetry attributes consistent with the rest of the request.
public struct DDSRequestContext: Sendable {
    /// The authenticated principal making the request.
    public let principal: Principal
    /// The MCP request ID, if known. Used in log correlation.
    public let requestID: String?
    /// The transport that received this request (e.g. `"http"` or `"stdio"`).
    public let transport: String

    public init(principal: Principal, requestID: String? = nil, transport: String) {
        self.principal = principal
        self.requestID = requestID
        self.transport = transport
    }
}

extension ServiceContext {
    /// The ``DDSRequestContext`` for the currently-running task, if any.
    public var ddsMCPRequest: DDSRequestContext? {
        get { self[DDSRequestContextKey.self] }
        set { self[DDSRequestContextKey.self] = newValue }
    }
}

/// `ServiceContext` key for ``DDSRequestContext``.
public enum DDSRequestContextKey: ServiceContextKey {
    public typealias Value = DDSRequestContext
    public static let nameOverride: String? = "dds-mcp.request"
}

import DDSMCPCore

/// Task-local storage for the authenticated principal of the current request.
///
/// The Streamable HTTP transport authenticates each request, derives a
/// ``Principal`` from the JWT claims, and binds it to ``$current`` for the
/// lifetime of the request. MCP method handlers (registered via the SDK's
/// `Server.withMethodHandler`) read it back so they can construct a
/// ``DDSRequestContext`` and run ACL checks.
///
/// The stdio transport binds ``$current`` to ``Principal/local`` once at
/// startup; all stdio requests share that principal.
public enum PrincipalContext {
    /// The principal of the currently executing task, if any.
    @TaskLocal public static var current: Principal?

    /// The transport carrying the current request.
    @TaskLocal public static var transport: String = "unknown"
}

import MCP

/// A handler function for an MCP tool call.
///
/// Receives the call arguments (already validated against the input schema
/// by the SDK) along with the originating ``DDSRequestContext``, and returns a
/// ``CallTool/Result``.
public typealias ToolHandler = @Sendable (
    _ arguments: [String: Value]?,
    _ context: DDSRequestContext
) async throws -> CallTool.Result

/// One registered tool — its MCP descriptor, the datasource it belongs to,
/// and the handler that runs on `tools/call`.
public struct RegisteredTool: Sendable {
    /// The datasource this tool targets. Used for ACL evaluation.
    public let datasource: DatasourceID
    /// The MCP tool descriptor served on `tools/list`.
    public let tool: Tool
    /// The handler invoked on `tools/call`.
    public let handler: ToolHandler

    public init(datasource: DatasourceID, tool: Tool, handler: @escaping ToolHandler) {
        self.datasource = datasource
        self.tool = tool
        self.handler = handler
    }
}

/// Thread-safe registry for the set of MCP tools the server exposes.
///
/// Datasources call ``register(_:)`` during their `register(tools:resources:)`
/// method. The registry exposes ``list(for:)`` and ``call(name:arguments:context:)``
/// — both ACL-gated against the calling principal.
public actor ToolRegistry {
    private var tools: [String: RegisteredTool] = [:]
    private let acl: ACL

    public init(acl: ACL) {
        self.acl = acl
    }

    /// Registers a tool. Tool names must be unique across datasources;
    /// registering a duplicate name throws ``DDSMCPError/internal(_:)``.
    public func register(_ tool: RegisteredTool) throws {
        guard tools[tool.tool.name] == nil else {
            throw DDSMCPError.internal("duplicate tool name: \(tool.tool.name)")
        }
        tools[tool.tool.name] = tool
    }

    /// Returns the list of MCP ``Tool`` descriptors visible to ``principal``.
    public func list(for principal: Principal) -> [Tool] {
        tools.values
            .filter { acl.isAllowed(principal: principal, datasource: $0.datasource, tool: $0.tool.name) }
            .map(\.tool)
            .sorted { $0.name < $1.name }
    }

    /// Dispatches a `tools/call` to the matching handler after ACL evaluation.
    ///
    /// - Throws: ``DDSMCPError/notFound(_:)`` if the tool is not registered;
    ///           ``DDSMCPError/forbidden(_:)`` if the principal is not allowed;
    ///           the underlying handler's error otherwise.
    public func call(
        name: String,
        arguments: [String: Value]?,
        context: DDSRequestContext
    ) async throws -> CallTool.Result {
        guard let registered = tools[name] else {
            throw DDSMCPError.notFound("tool not found: \(name)")
        }
        guard acl.isAllowed(principal: context.principal, datasource: registered.datasource, tool: name) else {
            throw DDSMCPError.forbidden("tool not allowed for principal: \(name)")
        }
        return try await registered.handler(arguments, context)
    }

    /// All registered tools, regardless of ACL. Intended for diagnostics only.
    public func allTools() -> [RegisteredTool] {
        Array(tools.values)
    }
}

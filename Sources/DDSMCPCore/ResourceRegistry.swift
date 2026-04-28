import MCP

/// Handler for a registered resource. Returns the contents that satisfy a
/// `resources/read` for the given URI (the URI may match a template).
public typealias ResourceHandler = @Sendable (
    _ uri: String,
    _ context: DDSRequestContext
) async throws -> [Resource.Content]

/// Predicate used by a registered resource to decide whether a given URI
/// belongs to it. Templates evaluate against the URI string.
public typealias ResourceURIMatcher = @Sendable (_ uri: String) -> Bool

/// One registered resource — its MCP descriptor (or template), the
/// datasource it belongs to, the URI matcher, and the read handler.
public struct RegisteredResource: Sendable {
    /// The datasource this resource targets. Used for ACL evaluation.
    public let datasource: DatasourceID
    /// A logical, ACL-friendly name for this resource (matches against the ACL
    /// `tools` set, since the ACL config language treats tools and named
    /// resources uniformly).
    public let name: String
    /// Optional concrete resource descriptor — present when the resource has
    /// a known, listable URI. `nil` for template-only resources.
    public let descriptor: Resource?
    /// Optional template descriptor — present for parameterised resource URIs.
    public let template: Resource.Template?
    /// Returns `true` if the given URI is served by this resource.
    public let matches: ResourceURIMatcher
    /// The handler invoked on `resources/read`.
    public let handler: ResourceHandler

    public init(
        datasource: DatasourceID,
        name: String,
        descriptor: Resource? = nil,
        template: Resource.Template? = nil,
        matches: @escaping ResourceURIMatcher,
        handler: @escaping ResourceHandler
    ) {
        self.datasource = datasource
        self.name = name
        self.descriptor = descriptor
        self.template = template
        self.matches = matches
        self.handler = handler
    }
}

/// Thread-safe registry for the set of MCP resources the server exposes.
public actor ResourceRegistry {
    private var resources: [RegisteredResource] = []
    private let acl: ACL

    public init(acl: ACL) {
        self.acl = acl
    }

    /// Registers a resource.
    public func register(_ resource: RegisteredResource) {
        resources.append(resource)
    }

    /// All concrete resource descriptors visible to ``principal``, sorted by
    /// URI. Template-only resources are excluded — callers should use
    /// ``listTemplates(for:)`` for those.
    public func list(for principal: Principal) -> [Resource] {
        resources
            .filter { acl.isAllowed(principal: principal, datasource: $0.datasource, tool: $0.name) }
            .compactMap(\.descriptor)
            .sorted { $0.uri < $1.uri }
    }

    /// All resource templates visible to ``principal``.
    public func listTemplates(for principal: Principal) -> [Resource.Template] {
        resources
            .filter { acl.isAllowed(principal: principal, datasource: $0.datasource, tool: $0.name) }
            .compactMap(\.template)
            .sorted { $0.uriTemplate < $1.uriTemplate }
    }

    /// Reads the contents of the resource at ``uri``.
    /// - Throws: ``DDSMCPError/notFound(_:)`` if no resource matches the URI;
    ///           ``DDSMCPError/forbidden(_:)`` if ACL denies the principal.
    public func read(
        uri: String,
        context: DDSRequestContext
    ) async throws -> [Resource.Content] {
        for registered in resources where registered.matches(uri) {
            guard
                acl.isAllowed(
                    principal: context.principal,
                    datasource: registered.datasource,
                    tool: registered.name)
            else {
                throw DDSMCPError.forbidden("resource not allowed for principal: \(uri)")
            }
            return try await registered.handler(uri, context)
        }
        throw DDSMCPError.notFound("resource not found: \(uri)")
    }
}

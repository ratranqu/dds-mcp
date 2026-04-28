/// The kind of a datasource. New datasource backends register a new case.
public enum DatasourceKind: String, Hashable, Sendable, Codable {
    case postgres
}

/// Static, configuration-time identity of a datasource.
public struct DatasourceDescriptor: Hashable, Sendable {
    /// The datasource identifier.
    public let id: DatasourceID
    /// The kind of datasource backend.
    public let kind: DatasourceKind
    /// Read or read-write mode.
    public let mode: DatasourceMode

    public init(id: DatasourceID, kind: DatasourceKind, mode: DatasourceMode) {
        self.id = id
        self.kind = kind
        self.mode = mode
    }
}

/// A datasource — one connection target the MCP server can query against.
///
/// Datasource backends conform to ``Datasource`` and register the tools and
/// resources they expose by appending to the supplied registries during
/// ``register(tools:resources:)``. The server itself does not know about
/// Postgres specifically — adding a new backend means writing a new conformer.
public protocol Datasource: Sendable {
    /// The static identity of this datasource.
    var descriptor: DatasourceDescriptor { get }

    /// Start the datasource: open a connection pool, perform schema
    /// introspection, and so on. Called once during server startup.
    func start() async throws

    /// Stop the datasource. Called once during server shutdown.
    func stop() async

    /// Lightweight liveness probe. Returns `true` if the underlying connection
    /// target is reachable.
    func health() async -> Bool

    /// Register the tools and resources this datasource exposes with the
    /// supplied registries.
    func register(tools: ToolRegistry, resources: ResourceRegistry) async throws
}

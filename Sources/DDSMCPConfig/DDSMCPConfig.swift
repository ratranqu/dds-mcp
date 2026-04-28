import DDSMCPCore

/// The top-level configuration for the dds-mcp server.
///
/// Loaded from a YAML file (typically mounted from a Kubernetes ConfigMap
/// in production). See `examples/config.example.yaml` for a fully-populated
/// example, and `docs/Configuration.md` for the field-by-field reference.
public struct DDSMCPConfig: Sendable, Codable, Equatable {
    /// Server (transport, bind address, public URL) configuration.
    public var server: ServerConfig
    /// OAuth 2.1 resource-server configuration.
    public var oauth: OAuthConfig
    /// Telemetry (OpenTelemetry) configuration.
    public var telemetry: TelemetryConfig
    /// Configured datasources, in source order.
    public var datasources: [DatasourceConfig]
    /// Access-control rules.
    public var acl: [ACLRule]
    /// Saved query templates exposed as resources / tools.
    public var savedQueries: [SavedQueryConfig]

    public init(
        server: ServerConfig,
        oauth: OAuthConfig,
        telemetry: TelemetryConfig,
        datasources: [DatasourceConfig],
        acl: [ACLRule],
        savedQueries: [SavedQueryConfig] = []
    ) {
        self.server = server
        self.oauth = oauth
        self.telemetry = telemetry
        self.datasources = datasources
        self.acl = acl
        self.savedQueries = savedQueries
    }
}

/// Server / transport configuration.
public struct ServerConfig: Sendable, Codable, Equatable {
    /// The transport the server uses to accept MCP traffic.
    public enum Transport: String, Sendable, Codable {
        /// Streamable HTTP — recommended for production / Kubernetes deployments.
        case http
        /// stdio — used for local development; no authentication is enforced.
        case stdio
    }

    /// HTTP transport-specific configuration.
    public struct HTTP: Sendable, Codable, Equatable {
        /// IP/hostname to bind to. Defaults to `0.0.0.0`.
        public var bind: String
        /// TCP port to listen on. Defaults to `8080`.
        public var port: Int
        /// Externally-visible URL of this server. Used to populate the
        /// OAuth `resource_metadata` document at
        /// `/.well-known/oauth-protected-resource`.
        public var publicURL: String

        public init(bind: String = "0.0.0.0", port: Int = 8080, publicURL: String) {
            self.bind = bind
            self.port = port
            self.publicURL = publicURL
        }
    }

    /// Selected transport.
    public var transport: Transport
    /// HTTP transport configuration. Required when ``transport`` is ``Transport/http``.
    public var http: HTTP?

    public init(transport: Transport = .http, http: HTTP? = nil) {
        self.transport = transport
        self.http = http
    }
}

/// OAuth 2.1 resource-server configuration.
///
/// The server validates JWT bearer tokens against the configured issuer's
/// JWKS. It is *not* an authorization server.
public struct OAuthConfig: Sendable, Codable, Equatable {
    /// When `false`, no token validation is performed (only allowed when
    /// the transport is ``ServerConfig/Transport/stdio``).
    public var enabled: Bool
    /// The OAuth 2.1 issuer URL. JWKS is fetched from
    /// `${issuerURL}/.well-known/jwks.json` (override with ``jwksURL``).
    public var issuerURL: String
    /// Optional explicit JWKS URL — used when the issuer's well-known
    /// document is not at the standard location.
    public var jwksURL: String?
    /// Required JWT `aud` claim.
    public var audience: String
    /// JWKS refresh interval in seconds.
    public var jwksRefreshSeconds: Int
    /// Scopes that *must* be present on the bearer token. The empty set
    /// disables the scope check.
    public var requiredScopes: Set<String>
    /// JWT claim name whose value (a string array) populates
    /// ``Principal/groups``. Defaults to `groups`. The claim `roles` is
    /// also consulted as a fallback.
    public var groupsClaim: String

    public init(
        enabled: Bool = true,
        issuerURL: String,
        jwksURL: String? = nil,
        audience: String,
        jwksRefreshSeconds: Int = 3600,
        requiredScopes: Set<String> = [],
        groupsClaim: String = "groups"
    ) {
        self.enabled = enabled
        self.issuerURL = issuerURL
        self.jwksURL = jwksURL
        self.audience = audience
        self.jwksRefreshSeconds = jwksRefreshSeconds
        self.requiredScopes = requiredScopes
        self.groupsClaim = groupsClaim
    }
}

/// OpenTelemetry / swift-otel configuration.
public struct TelemetryConfig: Sendable, Codable, Equatable {
    public struct OTLP: Sendable, Codable, Equatable {
        public enum Wire: String, Sendable, Codable {
            case grpc
            case http
        }
        /// OTLP endpoint URL (gRPC: `host:port`; HTTP: full URL).
        public var endpoint: String
        /// Wire protocol.
        public var wire: Wire
        /// Static headers (e.g. `authorization`).
        public var headers: [String: String]

        public init(endpoint: String, wire: Wire = .grpc, headers: [String: String] = [:]) {
            self.endpoint = endpoint
            self.wire = wire
            self.headers = headers
        }
    }

    public struct Sampling: Sendable, Codable, Equatable {
        public enum Strategy: String, Sendable, Codable {
            case alwaysOn = "always-on"
            case alwaysOff = "always-off"
            case parentBased = "parentbased-traceidratio"
            case traceIDRatio = "traceidratio"
        }
        public var strategy: Strategy
        /// Sample fraction in `[0, 1]`. Used by ratio strategies; ignored otherwise.
        public var ratio: Double

        public init(strategy: Strategy = .parentBased, ratio: Double = 1.0) {
            self.strategy = strategy
            self.ratio = ratio
        }
    }

    /// Service name reported as `service.name`.
    public var serviceName: String
    /// OTLP exporter configuration.
    public var otlp: OTLP
    /// Sampling configuration.
    public var sampling: Sampling

    public init(
        serviceName: String = "dds-mcp",
        otlp: OTLP,
        sampling: Sampling = Sampling()
    ) {
        self.serviceName = serviceName
        self.otlp = otlp
        self.sampling = sampling
    }
}

/// Configuration for one datasource.
public struct DatasourceConfig: Sendable, Codable, Equatable {
    public struct PostgresOptions: Sendable, Codable, Equatable {
        public struct Pool: Sendable, Codable, Equatable {
            public var minimum: Int
            public var maximum: Int
            public init(minimum: Int = 2, maximum: Int = 16) {
                self.minimum = minimum
                self.maximum = maximum
            }
        }
        public struct Limits: Sendable, Codable, Equatable {
            public var queryTimeoutSeconds: Int
            public var maxRows: Int
            public var maxResultBytes: Int
            public init(
                queryTimeoutSeconds: Int = 30,
                maxRows: Int = 10_000,
                maxResultBytes: Int = 8 * 1024 * 1024
            ) {
                self.queryTimeoutSeconds = queryTimeoutSeconds
                self.maxRows = maxRows
                self.maxResultBytes = maxResultBytes
            }
        }
        public struct Schema: Sendable, Codable, Equatable {
            public var introspectOnStartup: Bool
            /// `0` disables periodic refresh; clients can still call
            /// `postgres.refresh_schema` to force a reload.
            public var refreshTTLSeconds: Int
            public init(introspectOnStartup: Bool = true, refreshTTLSeconds: Int = 0) {
                self.introspectOnStartup = introspectOnStartup
                self.refreshTTLSeconds = refreshTTLSeconds
            }
        }

        /// The Postgres connection URL. Supports `postgres://` and `postgresql://`.
        public var url: String
        /// Connection pool sizing.
        public var pool: Pool
        /// Per-query limits.
        public var limits: Limits
        /// Schema-introspection behavior.
        public var schema: Schema

        public init(url: String, pool: Pool = Pool(), limits: Limits = Limits(), schema: Schema = Schema()) {
            self.url = url
            self.pool = pool
            self.limits = limits
            self.schema = schema
        }
    }

    /// The datasource identifier.
    public var id: DatasourceID
    /// The datasource backend kind.
    public var kind: DatasourceKind
    /// Read or read-write mode.
    public var mode: DatasourceMode
    /// Postgres-specific options. Required when ``kind`` is ``DatasourceKind/postgres``.
    public var postgres: PostgresOptions?

    public init(
        id: DatasourceID,
        kind: DatasourceKind,
        mode: DatasourceMode = .readOnly,
        postgres: PostgresOptions? = nil
    ) {
        self.id = id
        self.kind = kind
        self.mode = mode
        self.postgres = postgres
    }
}

/// One saved query template — exposed both as an MCP Resource and as a
/// dedicated tool. Parameter substitution uses `:name` placeholders.
public struct SavedQueryConfig: Sendable, Codable, Equatable {
    /// One declared parameter.
    public struct Parameter: Sendable, Codable, Equatable {
        public enum DataType: String, Sendable, Codable {
            case string
            case integer
            case number
            case boolean
            case timestamp
        }
        public var name: String
        public var type: DataType
        public var required: Bool
        /// Default value as a string; coerced into ``type`` at call time.
        public var `default`: String?
        public var description: String?

        public init(
            name: String,
            type: DataType,
            required: Bool = true,
            default: String? = nil,
            description: String? = nil
        ) {
            self.name = name
            self.type = type
            self.required = required
            self.default = `default`
            self.description = description
        }
    }

    /// Saved-query name. Becomes the tool name suffix (`postgres.saved.<name>`)
    /// and the resource URI segment (`mcp://saved-queries/<name>`).
    public var name: String
    /// The datasource the query runs against.
    public var datasource: DatasourceID
    /// Human-readable description; exposed in the tool/resource description.
    public var description: String?
    /// Declared parameters.
    public var parameters: [Parameter]
    /// SQL template. Use `:name` placeholders.
    public var sql: String

    public init(
        name: String,
        datasource: DatasourceID,
        description: String? = nil,
        parameters: [Parameter] = [],
        sql: String
    ) {
        self.name = name
        self.datasource = datasource
        self.description = description
        self.parameters = parameters
        self.sql = sql
    }
}


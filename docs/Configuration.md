# Configuration

`dds-mcp` is configured by a single YAML file passed via
`--config /path/to/config.yaml`. A fully populated example lives in
[`examples/config.example.yaml`](../examples/config.example.yaml).

This page is the field-by-field reference. Sections are required in
roughly the order shown.

## Secret resolution

Any string anywhere in the file may use these interpolations, expanded
**before** the file is decoded:

| Pattern | Behaviour |
|---|---|
| `${env:NAME}` | Replaced with the env var. **Fails fast** if unset. |
| `${env:NAME:default}` | Replaced with the env var, falling back to `default`. |
| `${file:/abs/path}` | Replaced with the file's contents (trailing newline stripped). Suitable for K8s `Secret` mounts at `/run/secrets/...`. |

Hard-failing on missing env vars is intentional: a misconfiguration
turns into a clear startup error rather than a confusing runtime error
later.

## `server`

```yaml
server:
  transport: http        # http | stdio
  http:
    bind: 0.0.0.0
    port: 8080
    publicURL: https://mcp.example.com
```

| Field | Type | Default | Notes |
|---|---|---|---|
| `transport` | enum | `http` | `http` for production / Kubernetes; `stdio` for one-user local dev (no auth, single principal). |
| `http.bind` | string | `0.0.0.0` | Listening interface. |
| `http.port` | int | `8080` | TCP port. |
| `http.publicURL` | string | — | The externally-reachable URL of this server. Used to populate the OAuth `resource_metadata` document at `/.well-known/oauth-protected-resource`. **Required** for HTTP transport. |

When `transport: http`, `oauth.enabled` **must** be `true` — there is
no other supported authentication mode for the HTTP transport.

## `oauth`

```yaml
oauth:
  enabled: true
  issuerURL: https://idp.example.com/realms/dds
  jwksURL: https://idp.example.com/realms/dds/.well-known/jwks.json   # optional
  audience: dds-mcp
  jwksRefreshSeconds: 3600
  requiredScopes: [mcp.use]
  groupsClaim: groups
```

| Field | Type | Default | Notes |
|---|---|---|---|
| `enabled` | bool | `true` | Set `false` only when `transport: stdio`. |
| `issuerURL` | string | — | Required `iss` claim value. |
| `jwksURL` | string | derived | Defaults to `${issuerURL}/.well-known/jwks.json`. Override only if your IdP places the JWKS elsewhere. |
| `audience` | string | — | Required `aud` claim value. |
| `jwksRefreshSeconds` | int | `3600` | TTL for the JWKS cache. The cache refreshes synchronously when older than this. |
| `requiredScopes` | string[] | `[]` | If non-empty, the bearer token must carry **all** listed scopes. |
| `groupsClaim` | string | `groups` | Name of the JWT claim whose array is mapped to `Principal.groups`. `roles` is consulted as a fallback. |

See [OAuth.md](OAuth.md) for IdP-specific recipes.

## `telemetry`

```yaml
telemetry:
  serviceName: dds-mcp
  otlp:
    endpoint: ${env:OTEL_EXPORTER_OTLP_ENDPOINT}
    wire: grpc                     # grpc | http
    headers:
      authorization: ${file:/run/secrets/otel-bearer}
  sampling:
    strategy: parentbased-traceidratio
    ratio: 1.0
```

| Field | Type | Default | Notes |
|---|---|---|---|
| `serviceName` | string | `dds-mcp` | Reported as `service.name`. |
| `otlp.endpoint` | string | — | OTLP endpoint URL. For `wire: grpc`, `host:port`; for `wire: http`, full URL. |
| `otlp.wire` | enum | `grpc` | `grpc` or `http`. |
| `otlp.headers` | map | `{}` | Static headers (e.g. authorization). |
| `sampling.strategy` | enum | `parentbased-traceidratio` | `always-on`, `always-off`, `parentbased-traceidratio`, `traceidratio`. |
| `sampling.ratio` | number | `1.0` | Sample fraction in `[0, 1]`. |

Logs, metrics, and traces are all exported via the same OTLP exporter
configuration. To disable a signal entirely, use the standard OTel env
vars (`OTEL_LOGS_EXPORTER=none`, etc.).

## `datasources[]`

```yaml
datasources:
  - id: trades
    kind: postgres
    mode: read-only
    postgres:
      url: ${env:TRADES_DB_URL}
      pool:   { minimum: 2, maximum: 16 }
      limits: { queryTimeoutSeconds: 30, maxRows: 10000, maxResultBytes: 8388608 }
      schema: { introspectOnStartup: true, refreshTTLSeconds: 0 }
```

| Field | Type | Default | Notes |
|---|---|---|---|
| `id` | string | — | Stable identifier; matches `^[A-Za-z][A-Za-z0-9_-]{0,63}$`. Used in tool names (`{id}.query`), resource URIs, ACL rules, and telemetry attributes. |
| `kind` | enum | — | `postgres` for now. New backends register a new case. |
| `mode` | enum | `read-only` | `read-only` (the default) or `read-write`. Write tools register only for `read-write` datasources. |
| `postgres.url` | string | — | `postgres://` or `postgresql://` URL. The `sslmode` query parameter is honoured (`disable`, `prefer`, `require`, `verify-ca`, `verify-full`). |
| `postgres.pool.minimum` | int | `2` | Idle connections kept open. |
| `postgres.pool.maximum` | int | `16` | Hard cap on concurrent connections. |
| `postgres.limits.queryTimeoutSeconds` | int | `30` | Per-query deadline. Exceeding it raises `DDSMCPError.timeout`. |
| `postgres.limits.maxRows` | int | `10000` | Result row cap. The result is marked `truncated: true` when reached. |
| `postgres.limits.maxResultBytes` | int | `8388608` | Approximate JSON byte cap. Enforced together with `maxRows`. |
| `postgres.schema.introspectOnStartup` | bool | `true` | Run schema introspection during `start()`. Disable if you've got a huge catalog and want the first request to drive introspection instead. |
| `postgres.schema.refreshTTLSeconds` | int | `0` | `0` disables periodic refresh. The `{id}.refresh_schema` tool always works. |

**Read-only enforcement** is belt-and-braces:

1. The statement classifier rejects anything not starting with
   `SELECT/WITH/EXPLAIN/SHOW/VALUES/TABLE` (and rejects
   `EXPLAIN ANALYZE` and multi-statement scripts).
2. Every read-only query runs inside `BEGIN READ ONLY; … COMMIT;`.
3. Operators are strongly encouraged to use a Postgres role that only
   has `SELECT` grants. This is what stops a bug in (1) or (2) from
   actually being able to write.

## `acl[]`

```yaml
acl:
  - principal:
      anyGroup: [traders]
    allow:
      - datasource: trades
        tools: [postgres.query, postgres.list_tables]
  - principal:
      scopes: [mcp.admin]
    allow:
      - datasource: trades
        tools: ["*"]
```

The default policy is **deny**: a request that no rule matches is
rejected. Empty matchers (no `subject`, `scopes`, `anyGroup`, or
`localDev` set) deliberately match nothing — this protects you from
accidentally publishing a world-readable rule.

| Field | Type | Notes |
|---|---|---|
| `principal.subject` | string | Match by exact `sub` claim. |
| `principal.scopes` | string[] | Match if the principal has **all** listed scopes (AND). |
| `principal.anyGroup` | string[] | Match if the principal is in **any** listed group (OR). |
| `principal.localDev` | bool | Match the synthetic local principal used by the stdio transport. Required to allow access via stdio. |
| `allow[].datasource` | string | Datasource id. Must reference a configured datasource. |
| `allow[].tools` | string[] | Tool names. The literal `"*"` matches every tool registered on that datasource. |

Tools registered by Postgres are namespaced as `{datasource_id}.tool`,
e.g. `trades.query`, `trades.list_tables`, `trades.saved.<name>`.

See [ACL.md](ACL.md) for end-to-end examples.

## `savedQueries[]`

Saved queries are exposed twice — once as a tool
(`{datasource}.saved.{name}`) and once as a resource
(`mcp://saved-queries/{name}`). Parameters use `:name` placeholders;
they are translated to `$N` bind parameters at execution time, so
values are never spliced into SQL.

```yaml
savedQueries:
  - name: trades_by_trader
    datasource: trades
    description: List recent trades for a given trader.
    parameters:
      - { name: traderId, type: integer, required: true,  description: "Trader.id" }
      - { name: limit,    type: integer, required: false, default: "100" }
    sql: |
      SELECT t.id, t.volume, t.price, t.timestamp,
             i.name AS instrument, v.name AS venue
      FROM trade t
      JOIN instrument i ON i.id = t.instrument_id
      JOIN venue v      ON v.id = i.venue_id
      WHERE t.trader_id = :traderId
      ORDER BY t.timestamp DESC
      LIMIT :limit
```

`type` is one of `string`, `integer`, `number`, `boolean`, `timestamp`.
The validator ensures every `:name` placeholder used in `sql` is
declared in `parameters[]` and that read-only datasources only carry
SELECT-shaped saved queries.

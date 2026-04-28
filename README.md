# dds-mcp

A Model Context Protocol (MCP) server for querying datasources, written in Swift.
The first supported datasource is PostgreSQL; the architecture is designed to
make additional datasources straightforward to add.

## Features

- **MCP server** built on the [Swift MCP SDK](https://github.com/modelcontextprotocol/swift-sdk),
  exposing tools and resources for schema discovery and querying.
- **Streamable HTTP** transport (for Kubernetes deployment) and **stdio** transport
  (for local development).
- **OAuth 2.1 resource server** — verifies JWT bearer tokens against an external
  identity provider's JWKS. The MCP server is *not* an authorization server.
- **Per-datasource and per-tool ACL**, evaluated against the authenticated subject's
  claims (subject, scope, group).
- **Read-only by default**, with a per-datasource opt-in for writes; read-only mode
  is enforced by AST classification, `SET TRANSACTION READ ONLY`, **and** a Postgres
  role with only `SELECT` grants.
- **Schema introspection** at startup with a `postgres.refresh_schema` tool to
  re-introspect on demand. Optional TTL refresh.
- **Telemetry** — traces, metrics, and logs via [swift-otel](https://github.com/swift-otel/swift-otel)
  exported via OTLP. Per-tool latency histograms, per-datasource counters.
- **Service lifecycle** — built on
  [swift-service-lifecycle](https://github.com/swift-server/swift-service-lifecycle)
  with graceful shutdown.
- **Benchmarks** via [package-benchmark](https://github.com/ordo-one/package-benchmark)
  with regression gates.
- **Tests** via Swift Testing (unit) and a Testcontainers-style helper (integration).

## Quick start

```sh
docker compose up -d postgres
swift run dds-mcp serve --config examples/config.example.yaml
```

The server listens on `:8080` by default. Point an MCP client (e.g.
[mcp-inspector](https://github.com/modelcontextprotocol/inspector)) at
`http://localhost:8080/mcp` with a bearer token issued by the configured IdP.

## Documentation

- [Configuration reference](docs/Configuration.md)
- [OAuth setup](docs/OAuth.md) (Keycloak, Auth0, Okta examples)
- [ACL reference](docs/ACL.md)
- [Postgres datasource](docs/Datasources/Postgres.md)
- [Deployment / Docker](docs/Deployment/Docker.md)
- [Deployment / Kustomize](docs/Deployment/Kustomize.md)
- [Telemetry](docs/Telemetry.md)
- [Benchmarks](docs/Benchmarks.md)
- [Adding a datasource](docs/Extending.md)

API reference (DocC) is published to GitHub Pages on every push to `main`.

## Project structure

```
Sources/
  DDSMCPCore/      Datasource protocol, ACL, telemetry helpers
  DDSMCPConfig/    YAML config loader + secret resolution + saved queries
  DDSMCPPostgres/  PostgresNIO-based datasource, schema introspection, tools, resources
  DDSMCPServer/    Tool & Resource registries, OAuth, transports
  dds-mcp/         Executable; ServiceGroup wiring
Tests/             Swift Testing unit + integration tests
Benchmarks/        package-benchmark targets
deploy/kustomize/  Kubernetes manifests (base + dev/prod overlays)
```

## Requirements

- Swift 6.1+ (the project tracks Swift 6.3 in CI)
- Linux (Ubuntu 24.04) or macOS 14+ for development
- Postgres 13+ for runtime / integration tests
- Docker or Podman for integration tests

## Contributing

All changes ship via pull request. CI runs:

- `swift-format` and `SwiftLint`
- `swift build` with strict concurrency
- Unit tests
- Integration tests against a real Postgres
- Coverage ratchet (PRs cannot lower coverage below `coverage-floor.txt`)
- `package-benchmark` regression gate

See [docs/Contributing.md](docs/Contributing.md).

## License

Apache-2.0. See [LICENSE](LICENSE).

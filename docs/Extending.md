# Adding a datasource

A datasource is a struct/actor conforming to ``Datasource`` from
`DDSMCPCore`. The minimum surface is:

```swift
public protocol Datasource: Sendable {
    var descriptor: DatasourceDescriptor { get }
    func start() async throws
    func stop() async
    func health() async -> Bool
    func register(tools: ToolRegistry, resources: ResourceRegistry) async throws
}
```

See `DDSMCPPostgres.PostgresDatasource` for the canonical
implementation.

## Steps

1. **New module.** Add a library target under `Sources/DDSMCP<Backend>/`
   in `Package.swift`. Depend on `DDSMCPCore` and (probably)
   `DDSMCPConfig`.

2. **Extend `DatasourceKind`.** Add a case to the enum in
   `DDSMCPCore/Datasource.swift`. Update YAML decoding by adding the
   relevant config block to `DatasourceConfig` (or use a generic
   `[String: Value]` blob if the schema is open-ended).

3. **Implement `Datasource`.** `start()` opens connections / fetches
   metadata; `stop()` shuts them down; `register(tools:resources:)`
   appends MCP tools and resources to the supplied registries with the
   datasource id namespaced into their names and URIs.

4. **Wire it up in the executable.** In `Sources/dds-mcp/Serve.swift`,
   add a switch case under `for ds in cfg.datasources { switch ds.kind
   { ... } }` that constructs your new type.

5. **Tests.**
   - **Unit:** anything that doesn't need the upstream — config
     mapping, query building, response decoding.
   - **Integration:** add a new file under
     `Tests/DDSMCPIntegrationTests/` modelled on
     `PostgresIntegrationTests`. Use a Testcontainers-style helper
     that's a sibling of `PostgresContainer.swift`.

6. **Docs.** Add `docs/Datasources/<Backend>.md` and link it from
   `README.md`.

7. **CI.** If your integration suite needs a service container,
   declare it under `services:` in `.github/workflows/ci.yml`.

## Read-only enforcement

If your backend supports read-only mode, replicate the Postgres
pattern: a statement classifier (or equivalent), a session-level
read-only setting, and a least-privilege backend role. Don't rely on
classification alone — bugs in lexers happen.

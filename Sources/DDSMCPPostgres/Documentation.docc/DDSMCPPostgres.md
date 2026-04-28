# ``DDSMCPPostgres``

PostgreSQL datasource backend for dds-mcp.

## Overview

`DDSMCPPostgres` plugs into ``DDSMCPCore/Datasource`` and provides:

- A ``PostgresDatasource`` actor that owns a connection pool, a cached
  schema catalog, and the MCP tools / resources for a configured
  Postgres target.
- Three layers of read-only enforcement: a statement classifier
  (``StatementClassifier``), `BEGIN READ ONLY; … COMMIT;`, and a
  recommended Postgres role with `SELECT`-only grants.
- Schema introspection (``SchemaIntrospection``) into a typed
  ``SchemaCatalog`` exposed both to tools and as MCP resources.
- Type-safe parameter binding (``ParameterBinding``) translating
  `:name` placeholders to `$N` with PostgresNIO bindings.
- A result encoder (``ResultEncoder``) producing a stable JSON
  envelope (`{columns, rows, rowCount, truncated}`).

See `docs/Datasources/Postgres.md` for the operator-facing
documentation.

## Topics

### Datasource

- ``PostgresDatasource``
- ``PostgresURL``

### Catalog

- ``SchemaCatalog``
- ``PGSchema``
- ``PGTable``
- ``PGColumn``
- ``PGForeignKey``
- ``SchemaIntrospection``

### Execution

- ``StatementClassifier``
- ``ParameterBinding``
- ``ResultEncoder``

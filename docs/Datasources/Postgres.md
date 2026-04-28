# Postgres datasource

The Postgres datasource is built on
[`PostgresNIO`](https://github.com/vapor/postgres-nio) and exposes the
following tools and resources for each configured datasource id `{id}`.

## Tools

| Tool | Description |
|---|---|
| `{id}.list_schemas` | Lists schemas (namespaces) found in the catalog. |
| `{id}.list_tables` | Lists tables in a given `schema` (defaults to `public`). |
| `{id}.describe_table` | Returns columns, primary key, and foreign keys for `{schema}.{table}`. |
| `{id}.query` | Runs a read-only SQL statement with optional `$N` bind parameters. |
| `{id}.refresh_schema` | Re-runs schema introspection. |
| `{id}.execute` | Read-write only. Same shape as `query`, no read-only enforcement. |
| `{id}.saved.<name>` | One per saved query, with typed parameters. |

`{id}.query`'s `params` array accepts strings, integers, numbers,
booleans, and nulls. Values are bound through Postgres's protocol —
they are never spliced into the SQL string. The SQL itself is passed
verbatim, but **classified** by the read-only enforcer first.

## Read-only enforcement

Three independent layers:

1. **Statement classification.** A quote- and comment-aware lexer
   inspects the leading keyword. Anything other than
   `SELECT`/`WITH`/`EXPLAIN`/`SHOW`/`VALUES`/`TABLE` is rejected.
   `EXPLAIN ANALYZE` (which physically runs the plan) is also
   rejected. Multi-statement scripts (`SELECT 1; DROP TABLE x`) are
   rejected.
2. **Transaction-level read-only.** Every read-only execution runs
   inside `BEGIN READ ONLY; … COMMIT;`. The database itself rejects
   writes.
3. **Role-level grants.** **Strongly recommended.** Provision the
   Postgres role used by a `read-only` datasource with only `SELECT`
   grants. This is what stops a bug in (1) or (2) from being able to
   write.

A datasource is promoted to writable by setting `mode: read-write` in
config. That registers `{id}.execute` and any write-capable saved
queries, and switches the read-only transaction wrapper off. The role
used should still be the *minimum* needed.

## Resources

| URI | Notes |
|---|---|
| `postgres://{id}/catalog` | Whole catalog as JSON. |
| `postgres://{id}/schemas/{schema}` | One schema's tables. |
| `postgres://{id}/schemas/{schema}/tables/{table}` | Columns + keys. |
| `postgres://{id}/schemas/{schema}/tables/{table}/sample` | Up to 50 rows from the table. |
| `mcp://saved-queries/{name}` | Saved-query definition. |

## Limits

Per-datasource caps are configured under `postgres.limits`:

- `queryTimeoutSeconds` — wall-clock deadline (default 30s). Exceeding
  it raises `DDSMCPError.timeout`.
- `maxRows` — row cap (default 10,000). Beyond this the server keeps
  draining the stream so the connection isn't wedged, but doesn't
  buffer further rows; the response is marked `truncated: true`.
- `maxResultBytes` — approximate JSON byte cap (default 8 MiB),
  enforced together with `maxRows`.

## Schema introspection

`introspectOnStartup: true` is the default — the server queries
`information_schema` and `pg_constraint` at startup. The catalog is
cached in memory and re-fetched only when:

- a client calls `{id}.refresh_schema`, or
- `schema.refreshTTLSeconds > 0` and the cache is older than the TTL.

System schemas (`pg_catalog`, `information_schema`, `pg_temp_*`,
`pg_toast_temp_*`) are excluded.

/// Read/write mode for a datasource, governing which tools the server
/// registers for it and which Postgres-side enforcement is applied.
///
/// The read-only default is enforced through belt-and-braces:
///
/// 1. **Statement classification** at the dispatch boundary rejects any
///    statement that is not a `SELECT`, `EXPLAIN` (without `ANALYZE`),
///    `WITH ... SELECT`, or `SHOW`.
/// 2. **Transaction-level read-only** — the server wraps every read-only query
///    in `BEGIN; SET TRANSACTION READ ONLY;` so the database refuses writes.
/// 3. **Role-level read-only** — operators are encouraged to provision the
///    Postgres role used by a read-only datasource with only `SELECT`
///    grants. This is what stops a bug in (1) or (2) from being able to
///    write.
///
/// Promoting a datasource to ``readWrite`` is an explicit, per-datasource
/// opt-in in YAML. Write tools are only registered when at least one
/// datasource is in ``readWrite`` mode.
public enum DatasourceMode: String, Hashable, Sendable, Codable {
    /// The default. Only read tools and resources are registered.
    case readOnly = "read-only"
    /// Writes are permitted. Operators must also provision a writable Postgres role.
    case readWrite = "read-write"
}

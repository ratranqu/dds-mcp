import Logging
import PostgresNIO

/// Introspects a Postgres database into a ``SchemaCatalog``.
///
/// Excludes the system schemas `pg_catalog` and `information_schema` from
/// the result so the catalog only reflects user-defined objects.
public struct SchemaIntrospection: Sendable {
    public init() {}

    /// Runs introspection queries via `client` and returns the catalog.
    public func introspect(_ client: PostgresClient, logger: Logger) async throws -> SchemaCatalog {
        async let columnsTask = fetchColumns(client, logger: logger)
        async let pkTask = fetchPrimaryKeys(client, logger: logger)
        async let fkTask = fetchForeignKeys(client, logger: logger)
        let columns = try await columnsTask
        let primaryKeys = try await pkTask
        let foreignKeys = try await fkTask

        // Bucket columns into (schema, table) → [PGColumn].
        var columnsByTable: [SchemaTableKey: [PGColumn]] = [:]
        var tableKindByKey: [SchemaTableKey: String] = [:]
        for c in columns {
            let key = SchemaTableKey(schema: c.schema, table: c.table)
            columnsByTable[key, default: []].append(
                PGColumn(
                    name: c.name,
                    dataType: c.dataType,
                    isNullable: c.isNullable,
                    ordinalPosition: c.ordinalPosition,
                    defaultValue: c.defaultValue))
            tableKindByKey[key] = c.tableKind
        }
        for cols in columnsByTable.keys {
            columnsByTable[cols]?.sort { $0.ordinalPosition < $1.ordinalPosition }
        }

        var pkByKey: [SchemaTableKey: [String]] = [:]
        for pk in primaryKeys {
            pkByKey[SchemaTableKey(schema: pk.schema, table: pk.table)] = pk.columns
        }

        var fkByKey: [SchemaTableKey: [PGForeignKey]] = [:]
        for fk in foreignKeys {
            fkByKey[SchemaTableKey(schema: fk.schema, table: fk.table), default: []].append(
                PGForeignKey(
                    name: fk.name,
                    columns: fk.columns,
                    referencedSchema: fk.referencedSchema,
                    referencedTable: fk.referencedTable,
                    referencedColumns: fk.referencedColumns))
        }

        // Group by schema.
        var tablesBySchema: [String: [PGTable]] = [:]
        for (key, cols) in columnsByTable {
            let table = PGTable(
                name: key.table,
                kind: tableKindByKey[key] ?? "BASE TABLE",
                columns: cols,
                primaryKey: pkByKey[key] ?? [],
                foreignKeys: fkByKey[key] ?? [])
            tablesBySchema[key.schema, default: []].append(table)
        }
        let schemas =
            tablesBySchema
            .map { name, tables in
                PGSchema(name: name, tables: tables.sorted { $0.name < $1.name })
            }
            .sorted { $0.name < $1.name }
        return SchemaCatalog(schemas: schemas)
    }

    // MARK: - Internal row types

    struct SchemaTableKey: Hashable, Sendable {
        let schema: String
        let table: String
    }

    struct ColumnRow: Sendable {
        let schema: String
        let table: String
        let tableKind: String
        let name: String
        let dataType: String
        let isNullable: Bool
        let ordinalPosition: Int
        let defaultValue: String?
    }

    struct PrimaryKeyRow: Sendable {
        let schema: String
        let table: String
        let columns: [String]
    }

    struct ForeignKeyRow: Sendable {
        let schema: String
        let table: String
        let name: String
        let columns: [String]
        let referencedSchema: String
        let referencedTable: String
        let referencedColumns: [String]
    }

    // MARK: - Queries

    private func fetchColumns(_ client: PostgresClient, logger: Logger) async throws -> [ColumnRow] {
        let sql: PostgresQuery = """
            SELECT c.table_schema, c.table_name, t.table_type,
                   c.column_name, c.data_type, c.is_nullable,
                   c.ordinal_position, c.column_default
            FROM information_schema.columns c
            JOIN information_schema.tables t
              ON t.table_schema = c.table_schema
             AND t.table_name = c.table_name
            WHERE c.table_schema NOT IN ('pg_catalog', 'information_schema')
              AND c.table_schema NOT LIKE 'pg_temp_%'
              AND c.table_schema NOT LIKE 'pg_toast_temp_%'
            """
        var rows: [ColumnRow] = []
        let stream = try await client.query(sql, logger: logger)
        for try await (
            schema, table, tableType, name, dataType, isNullable, ordinal, defaultValue
        ) in stream.decode(
            (String, String, String, String, String, String, Int, String?).self,
            context: .default)
        {
            rows.append(
                ColumnRow(
                    schema: schema,
                    table: table,
                    tableKind: tableType,
                    name: name,
                    dataType: dataType,
                    isNullable: isNullable.uppercased() == "YES",
                    ordinalPosition: ordinal,
                    defaultValue: defaultValue))
        }
        return rows
    }

    private func fetchPrimaryKeys(_ client: PostgresClient, logger: Logger) async throws -> [PrimaryKeyRow] {
        let sql: PostgresQuery = """
            SELECT n.nspname AS schema, c.relname AS table, a.attname AS column,
                   array_position(i.indkey, a.attnum) AS pos
            FROM pg_index i
            JOIN pg_class c ON c.oid = i.indrelid
            JOIN pg_namespace n ON n.oid = c.relnamespace
            JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = ANY(i.indkey)
            WHERE i.indisprimary
              AND n.nspname NOT IN ('pg_catalog', 'information_schema')
            ORDER BY n.nspname, c.relname, pos
            """
        var grouped: [SchemaTableKey: [(Int, String)]] = [:]
        let stream = try await client.query(sql, logger: logger)
        for try await (schema, table, column, pos) in stream.decode(
            (String, String, String, Int).self, context: .default)
        {
            grouped[SchemaTableKey(schema: schema, table: table), default: []].append((pos, column))
        }
        return grouped.map { key, pairs in
            let columns = pairs.sorted(by: { $0.0 < $1.0 }).map(\.1)
            return PrimaryKeyRow(schema: key.schema, table: key.table, columns: columns)
        }
    }

    private func fetchForeignKeys(_ client: PostgresClient, logger: Logger) async throws -> [ForeignKeyRow] {
        let sql: PostgresQuery = """
            SELECT con.conname,
                   sn.nspname AS schema, sc.relname AS table,
                   tn.nspname AS ref_schema, tc.relname AS ref_table,
                   ARRAY(
                       SELECT a.attname
                       FROM unnest(con.conkey) WITH ORDINALITY AS k(attnum, ord)
                       JOIN pg_attribute a ON a.attrelid = sc.oid AND a.attnum = k.attnum
                       ORDER BY k.ord) AS cols,
                   ARRAY(
                       SELECT a.attname
                       FROM unnest(con.confkey) WITH ORDINALITY AS k(attnum, ord)
                       JOIN pg_attribute a ON a.attrelid = tc.oid AND a.attnum = k.attnum
                       ORDER BY k.ord) AS ref_cols
            FROM pg_constraint con
            JOIN pg_class sc ON sc.oid = con.conrelid
            JOIN pg_namespace sn ON sn.oid = sc.relnamespace
            JOIN pg_class tc ON tc.oid = con.confrelid
            JOIN pg_namespace tn ON tn.oid = tc.relnamespace
            WHERE con.contype = 'f'
              AND sn.nspname NOT IN ('pg_catalog', 'information_schema')
            """
        var rows: [ForeignKeyRow] = []
        let stream = try await client.query(sql, logger: logger)
        for try await (name, schema, table, refSchema, refTable, cols, refCols) in stream.decode(
            (String, String, String, String, String, [String], [String]).self,
            context: .default)
        {
            rows.append(
                ForeignKeyRow(
                    schema: schema, table: table, name: name,
                    columns: cols,
                    referencedSchema: refSchema, referencedTable: refTable,
                    referencedColumns: refCols))
        }
        return rows
    }
}

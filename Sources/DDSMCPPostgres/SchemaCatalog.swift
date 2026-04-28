/// In-memory representation of a Postgres schema catalog.
///
/// Built by ``SchemaIntrospection`` at startup and cached by ``PostgresDatasource``;
/// served as MCP resources, and used to populate the `enum` of valid table
/// names in tool input schemas.
public struct SchemaCatalog: Hashable, Sendable, Codable {
    public var schemas: [PGSchema]

    public init(schemas: [PGSchema]) {
        self.schemas = schemas
    }

    /// Looks up a `(schema, table)` pair, returning `nil` if either is absent.
    public func table(schema: String, name: String) -> PGTable? {
        schemas.first(where: { $0.name == schema })?
            .tables.first(where: { $0.name == name })
    }
}

/// One Postgres schema (namespace) with its tables.
public struct PGSchema: Hashable, Sendable, Codable {
    public var name: String
    public var tables: [PGTable]

    public init(name: String, tables: [PGTable]) {
        self.name = name
        self.tables = tables
    }
}

/// A table or view, with column and key metadata.
public struct PGTable: Hashable, Sendable, Codable {
    public var name: String
    /// `BASE TABLE`, `VIEW`, `MATERIALIZED VIEW`, etc.
    public var kind: String
    public var columns: [PGColumn]
    public var primaryKey: [String]
    public var foreignKeys: [PGForeignKey]

    public init(
        name: String,
        kind: String,
        columns: [PGColumn],
        primaryKey: [String] = [],
        foreignKeys: [PGForeignKey] = []
    ) {
        self.name = name
        self.kind = kind
        self.columns = columns
        self.primaryKey = primaryKey
        self.foreignKeys = foreignKeys
    }
}

/// A column with its data type and nullability.
public struct PGColumn: Hashable, Sendable, Codable {
    public var name: String
    /// Postgres data type as reported by `information_schema` (e.g. `bigint`,
    /// `numeric`, `timestamp with time zone`).
    public var dataType: String
    public var isNullable: Bool
    public var ordinalPosition: Int
    public var defaultValue: String?

    public init(
        name: String,
        dataType: String,
        isNullable: Bool,
        ordinalPosition: Int,
        defaultValue: String? = nil
    ) {
        self.name = name
        self.dataType = dataType
        self.isNullable = isNullable
        self.ordinalPosition = ordinalPosition
        self.defaultValue = defaultValue
    }
}

/// A foreign-key relationship.
public struct PGForeignKey: Hashable, Sendable, Codable {
    public var name: String
    public var columns: [String]
    public var referencedSchema: String
    public var referencedTable: String
    public var referencedColumns: [String]

    public init(
        name: String,
        columns: [String],
        referencedSchema: String,
        referencedTable: String,
        referencedColumns: [String]
    ) {
        self.name = name
        self.columns = columns
        self.referencedSchema = referencedSchema
        self.referencedTable = referencedTable
        self.referencedColumns = referencedColumns
    }
}

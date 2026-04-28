import Foundation
import MCP
import PostgresNIO

import DDSMCPCore
import DDSMCPConfig

extension PostgresDatasource {
    /// Registers the standard Postgres tools (and any saved-query tools) with
    /// the supplied registry.
    func registerTools(tools: ToolRegistry) async throws {
        let id = descriptor.id

        try await tools.register(
            RegisteredTool(
                datasource: id,
                tool: Tool(
                    name: "\(id).list_schemas",
                    description: "List the schemas (namespaces) on the '\(id)' datasource.",
                    inputSchema: .object(["type": .string("object"), "properties": .object([:])]),
                    annotations: Tool.Annotations(readOnlyHint: true, openWorldHint: false))
            ) { [weak self] _, _ in
                guard let self else { throw DDSMCPError.internal("datasource gone") }
                let cat = await self.currentCatalog()
                let names = cat.schemas.map(\.name).sorted()
                return CallTool.Result(
                    textPreview: names.joined(separator: "\n"),
                    structured: .object(["schemas": .array(names.map(Value.string))]))
            })

        try await tools.register(
            RegisteredTool(
                datasource: id,
                tool: Tool(
                    name: "\(id).list_tables",
                    description: "List tables in a given schema on the '\(id)' datasource.",
                    inputSchema: .object([
                        "type": .string("object"),
                        "properties": .object([
                            "schema": .object([
                                "type": .string("string"),
                                "description": .string("Schema name. Defaults to 'public'."),
                            ])
                        ]),
                        "additionalProperties": .bool(false),
                    ]),
                    annotations: Tool.Annotations(readOnlyHint: true, openWorldHint: false))
            ) { [weak self] args, _ in
                guard let self else { throw DDSMCPError.internal("datasource gone") }
                let schemaName = args?["schema"]?.stringValue ?? "public"
                let cat = await self.currentCatalog()
                guard let s = cat.schemas.first(where: { $0.name == schemaName }) else {
                    throw DDSMCPError.notFound("schema '\(schemaName)' not in catalog")
                }
                let tableNames = s.tables.map(\.name)
                return CallTool.Result(
                    textPreview: tableNames.joined(separator: "\n"),
                    structured: .object([
                        "schema": .string(schemaName),
                        "tables": .array(tableNames.map(Value.string)),
                    ]))
            })

        try await tools.register(
            RegisteredTool(
                datasource: id,
                tool: Tool(
                    name: "\(id).describe_table",
                    description:
                        "Return columns, primary key, and foreign keys for a table on the '\(id)' datasource.",
                    inputSchema: .object([
                        "type": .string("object"),
                        "required": .array([.string("table")]),
                        "properties": .object([
                            "schema": .object([
                                "type": .string("string"),
                                "description": .string("Schema name. Defaults to 'public'."),
                            ]),
                            "table": .object([
                                "type": .string("string"),
                                "description": .string("Table name."),
                            ]),
                        ]),
                        "additionalProperties": .bool(false),
                    ]),
                    annotations: Tool.Annotations(readOnlyHint: true, openWorldHint: false))
            ) { [weak self] args, _ in
                guard let self else { throw DDSMCPError.internal("datasource gone") }
                let schemaName = args?["schema"]?.stringValue ?? "public"
                guard let tableName = args?["table"]?.stringValue else {
                    throw DDSMCPError.validation("missing required argument 'table'")
                }
                let cat = await self.currentCatalog()
                guard let table = cat.table(schema: schemaName, name: tableName) else {
                    throw DDSMCPError.notFound("\(schemaName).\(tableName) not found")
                }
                let json = try JSONEncoder().encode(table)
                let value = try JSONDecoder().decode(Value.self, from: json)
                let pretty = String(data: try JSONEncoder.pretty.encode(table), encoding: .utf8) ?? ""
                return CallTool.Result(textPreview: pretty, structured: value)
            })

        try await tools.register(
            RegisteredTool(
                datasource: id,
                tool: Tool(
                    name: "\(id).query",
                    description:
                        "Run a read-only SQL query against the '\(id)' datasource. "
                        + "The statement must be a SELECT/WITH/EXPLAIN/SHOW/VALUES/TABLE expression. "
                        + "Use $1, $2, ... placeholders and pass values via the 'params' array.",
                    inputSchema: .object([
                        "type": .string("object"),
                        "required": .array([.string("sql")]),
                        "properties": .object([
                            "sql": .object([
                                "type": .string("string"),
                                "description": .string("SQL statement to execute."),
                            ]),
                            "params": .object([
                                "type": .string("array"),
                                "description": .string("Bind parameter values, in $-index order."),
                                "items": .object([
                                    "anyOf": .array([
                                        .object(["type": .string("string")]),
                                        .object(["type": .string("integer")]),
                                        .object(["type": .string("number")]),
                                        .object(["type": .string("boolean")]),
                                        .object(["type": .string("null")]),
                                    ])
                                ]),
                            ]),
                        ]),
                        "additionalProperties": .bool(false),
                    ]),
                    annotations: Tool.Annotations(readOnlyHint: true, openWorldHint: false))
            ) { [weak self] args, _ in
                guard let self else { throw DDSMCPError.internal("datasource gone") }
                guard let sql = args?["sql"]?.stringValue else {
                    throw DDSMCPError.validation("missing required argument 'sql'")
                }
                let params = args?["params"]?.arrayValue ?? []
                let query = try buildAdHocQuery(sql: sql, params: params)
                let encoded = try await self.runReadOnlyQuery(query)
                return CallTool.Result(
                    textPreview: "rows: \(encoded.rowCount), truncated: \(encoded.truncated)",
                    structured: encoded.value)
            })

        try await tools.register(
            RegisteredTool(
                datasource: id,
                tool: Tool(
                    name: "\(id).refresh_schema",
                    description: "Re-introspect the schema catalog for the '\(id)' datasource.",
                    inputSchema: .object(["type": .string("object"), "properties": .object([:])]),
                    annotations: Tool.Annotations(readOnlyHint: true, openWorldHint: false))
            ) { [weak self] _, _ in
                guard let self else { throw DDSMCPError.internal("datasource gone") }
                try await self.refreshSchemaCatalog()
                return CallTool.Result(textPreview: "ok", structured: nil)
            })

        // Write tools — only when this datasource is read-write.
        if descriptor.mode == .readWrite {
            try await tools.register(
                RegisteredTool(
                    datasource: id,
                    tool: Tool(
                        name: "\(id).execute",
                        description:
                            "Run an arbitrary SQL statement against the '\(id)' datasource. "
                            + "Available only on read-write datasources.",
                        inputSchema: .object([
                            "type": .string("object"),
                            "required": .array([.string("sql")]),
                            "properties": .object([
                                "sql": .object(["type": .string("string")]),
                                "params": .object([
                                    "type": .string("array"),
                                    "items": .object([:]),
                                ]),
                            ]),
                            "additionalProperties": .bool(false),
                        ]),
                        annotations: Tool.Annotations(
                            readOnlyHint: false, destructiveHint: true, openWorldHint: false))
                ) { [weak self] args, _ in
                    guard let self else { throw DDSMCPError.internal("datasource gone") }
                    guard let sql = args?["sql"]?.stringValue else {
                        throw DDSMCPError.validation("missing required argument 'sql'")
                    }
                    let params = args?["params"]?.arrayValue ?? []
                    let query = try buildAdHocQuery(sql: sql, params: params)
                    let encoded = try await self.runWritableQuery(query)
                    return CallTool.Result(
                        textPreview: "rows: \(encoded.rowCount), truncated: \(encoded.truncated)",
                        structured: encoded.value)
                })
        }

        // Saved-query tools.
        for q in savedQueries {
            try await tools.register(
                RegisteredTool(
                    datasource: id,
                    tool: Tool(
                        name: "\(id).saved.\(q.name)",
                        description: q.description ?? "Run the '\(q.name)' saved query.",
                        inputSchema: savedQueryInputSchema(q),
                        annotations: Tool.Annotations(
                            readOnlyHint: descriptor.mode == .readOnly, openWorldHint: false))
                ) { [weak self] args, _ in
                    guard let self else { throw DDSMCPError.internal("datasource gone") }
                    let query = try ParameterBinding.build(
                        sql: q.sql, parameters: q.parameters, arguments: args)
                    let encoded: ResultEncoder.Encoded
                    if self.descriptor.mode == .readOnly {
                        encoded = try await self.runReadOnlyQuery(query)
                    } else {
                        encoded = try await self.runWritableQuery(query)
                    }
                    return CallTool.Result(
                        textPreview: "rows: \(encoded.rowCount), truncated: \(encoded.truncated)",
                        structured: encoded.value)
                })
        }
    }
}

// MARK: - Internal helpers

/// Builds a `PostgresQuery` from caller-supplied SQL and an array of values.
/// The SQL itself is *not* parameter-substituted by us — Postgres receives
/// the user's `$1, $2, ...` placeholders verbatim, with the values bound as
/// proper parameters (so injection through values is impossible). We do
/// classify the SQL and reject multi-statement scripts in
/// ``StatementClassifier``.
func buildAdHocQuery(sql: String, params: [Value]) throws -> PostgresQuery {
    var bindings = PostgresBindings(capacity: params.count)
    for v in params {
        switch v {
        case .null: bindings.appendNull()
        case .bool(let b): bindings.append(b, context: .default)
        case .int(let i): bindings.append(Int64(i), context: .default)
        case .double(let d): bindings.append(d, context: .default)
        case .string(let s): bindings.append(s, context: .default)
        case .data, .array, .object:
            throw DDSMCPError.validation("unsupported parameter type \(v)")
        }
    }
    return PostgresQuery(unsafeSQL: sql, binds: bindings)
}

/// Builds the JSON-Schema input schema for a saved-query tool.
func savedQueryInputSchema(_ q: SavedQueryConfig) -> Value {
    var properties: [String: Value] = [:]
    var required: [Value] = []
    for p in q.parameters {
        properties[p.name] = .object([
            "type": .string(jsonSchemaType(for: p.type)),
            "description": .string(p.description ?? ""),
        ])
        if p.required, p.default == nil {
            required.append(.string(p.name))
        }
    }
    var schema: [String: Value] = [
        "type": .string("object"),
        "properties": .object(properties),
        "additionalProperties": .bool(false),
    ]
    if !required.isEmpty {
        schema["required"] = .array(required)
    }
    return .object(schema)
}

func jsonSchemaType(for type: SavedQueryConfig.Parameter.DataType) -> String {
    switch type {
    case .string, .timestamp: "string"
    case .integer: "integer"
    case .number: "number"
    case .boolean: "boolean"
    }
}

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}

extension CallTool.Result {
    /// Convenience initializer used by the Postgres tool handlers. Bypasses
    /// the throwing `Output: Codable` overload — we already have a ``Value``.
    init(textPreview: String, structured: Value?) {
        self.init(
            content: [.text(text: textPreview, annotations: nil, _meta: nil)],
            structuredContent: structured)
    }
}

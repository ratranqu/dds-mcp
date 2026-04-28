import Foundation
import MCP
import PostgresNIO

import DDSMCPCore
import DDSMCPConfig

extension PostgresDatasource {
    /// Registers the standard Postgres resources for this datasource:
    ///
    /// - `postgres://{ds}/catalog` — the entire catalog as JSON
    /// - `postgres://{ds}/schemas/{schema}` — one schema's tables
    /// - `postgres://{ds}/schemas/{schema}/tables/{table}` — one table
    /// - `postgres://{ds}/schemas/{schema}/tables/{table}/sample` — N rows
    /// - `mcp://saved-queries/{name}` — saved query definition
    func registerResources(resources: ResourceRegistry) async {
        let id = descriptor.id

        await resources.register(
            RegisteredResource(
                datasource: id,
                name: "catalog",
                descriptor: Resource(
                    name: "\(id) catalog",
                    uri: "postgres://\(id)/catalog",
                    description: "Schema catalog for the '\(id)' datasource.",
                    mimeType: "application/json"),
                matches: { $0 == "postgres://\(id)/catalog" },
                handler: { [weak self] uri, _ in
                    guard let self else { throw DDSMCPError.internal("datasource gone") }
                    let cat = await self.currentCatalog()
                    let data = try JSONEncoder.pretty.encode(cat)
                    return [
                        Resource.Content.text(
                            String(data: data, encoding: .utf8) ?? "{}",
                            uri: uri,
                            mimeType: "application/json")
                    ]
                }))

        await resources.register(
            RegisteredResource(
                datasource: id,
                name: "schema",
                template: Resource.Template(
                    uriTemplate: "postgres://\(id)/schemas/{schema}",
                    name: "\(id) schema",
                    description: "Tables in a given schema.",
                    mimeType: "application/json"),
                matches: { uri in
                    uri.hasPrefix("postgres://\(id)/schemas/") && !uri.contains("/tables/")
                },
                handler: { [weak self] uri, _ in
                    guard let self else { throw DDSMCPError.internal("datasource gone") }
                    let schemaName = uri.components(separatedBy: "/schemas/").last ?? ""
                    let cat = await self.currentCatalog()
                    guard let s = cat.schemas.first(where: { $0.name == schemaName }) else {
                        throw DDSMCPError.notFound("schema '\(schemaName)' not in catalog")
                    }
                    let data = try JSONEncoder.pretty.encode(s)
                    return [
                        Resource.Content.text(
                            String(data: data, encoding: .utf8) ?? "{}",
                            uri: uri,
                            mimeType: "application/json")
                    ]
                }))

        await resources.register(
            RegisteredResource(
                datasource: id,
                name: "table",
                template: Resource.Template(
                    uriTemplate: "postgres://\(id)/schemas/{schema}/tables/{table}",
                    name: "\(id) table",
                    description: "Columns and keys for a table.",
                    mimeType: "application/json"),
                matches: { uri in
                    uri.hasPrefix("postgres://\(id)/schemas/") && uri.contains("/tables/")
                        && !uri.hasSuffix("/sample")
                },
                handler: { [weak self] uri, _ in
                    guard let self else { throw DDSMCPError.internal("datasource gone") }
                    let (schemaName, tableName) = try parseSchemaTable(uri: uri, datasource: id)
                    let cat = await self.currentCatalog()
                    guard let table = cat.table(schema: schemaName, name: tableName) else {
                        throw DDSMCPError.notFound("\(schemaName).\(tableName) not found")
                    }
                    let data = try JSONEncoder.pretty.encode(table)
                    return [
                        Resource.Content.text(
                            String(data: data, encoding: .utf8) ?? "{}",
                            uri: uri,
                            mimeType: "application/json")
                    ]
                }))

        await resources.register(
            RegisteredResource(
                datasource: id,
                name: "sample",
                template: Resource.Template(
                    uriTemplate: "postgres://\(id)/schemas/{schema}/tables/{table}/sample",
                    name: "\(id) sample rows",
                    description: "Sample of up to 50 rows from the named table.",
                    mimeType: "application/json"),
                matches: { uri in
                    uri.hasPrefix("postgres://\(id)/schemas/") && uri.hasSuffix("/sample")
                },
                handler: { [weak self] uri, _ in
                    guard let self else { throw DDSMCPError.internal("datasource gone") }
                    let trimmed = String(uri.dropLast("/sample".count))
                    let (schemaName, tableName) = try parseSchemaTable(uri: trimmed, datasource: id)
                    let cat = await self.currentCatalog()
                    guard cat.table(schema: schemaName, name: tableName) != nil else {
                        throw DDSMCPError.notFound("\(schemaName).\(tableName) not found")
                    }
                    let qIdent = qualifiedIdentifier(schema: schemaName, table: tableName)
                    let query: PostgresQuery = "SELECT * FROM \(unescaped: qIdent) LIMIT 50"
                    let encoded = try await self.runReadOnlyQuery(query)
                    let data = try JSONEncoder.pretty.encode(encoded.value)
                    return [
                        Resource.Content.text(
                            String(data: data, encoding: .utf8) ?? "{}",
                            uri: uri,
                            mimeType: "application/json")
                    ]
                }))

        for q in savedQueries {
            let uri = "mcp://saved-queries/\(q.name)"
            await resources.register(
                RegisteredResource(
                    datasource: id,
                    name: "saved.\(q.name)",
                    descriptor: Resource(
                        name: "saved query: \(q.name)",
                        uri: uri,
                        description: q.description,
                        mimeType: "application/json"),
                    matches: { $0 == uri },
                    handler: { _, _ in
                        let body: [String: Value] = [
                            "name": .string(q.name),
                            "datasource": .string(q.datasource.rawValue),
                            "description": .string(q.description ?? ""),
                            "sql": .string(q.sql),
                            "parameters": .array(q.parameters.map { p in
                                .object([
                                    "name": .string(p.name),
                                    "type": .string(p.type.rawValue),
                                    "required": .bool(p.required),
                                    "default": p.default.map(Value.string) ?? .null,
                                    "description": .string(p.description ?? ""),
                                ])
                            }),
                        ]
                        let data = try JSONEncoder.pretty.encode(Value.object(body))
                        return [
                            Resource.Content.text(
                                String(data: data, encoding: .utf8) ?? "{}",
                                uri: uri,
                                mimeType: "application/json")
                        ]
                    }))
        }
    }
}

/// Quotes a Postgres identifier — wraps in double quotes and escapes any
/// embedded `"` by doubling.
func quoteIdentifier(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}

/// Returns `"schema"."table"`.
func qualifiedIdentifier(schema: String, table: String) -> String {
    "\(quoteIdentifier(schema)).\(quoteIdentifier(table))"
}

/// Parses `postgres://{ds}/schemas/{schema}/tables/{table}` (datasource prefix
/// already known) into `(schema, table)`.
func parseSchemaTable(uri: String, datasource: DatasourceID) throws -> (String, String) {
    let prefix = "postgres://\(datasource)/schemas/"
    guard uri.hasPrefix(prefix) else {
        throw DDSMCPError.validation("invalid resource URI: \(uri)")
    }
    let tail = String(uri.dropFirst(prefix.count))
    let parts = tail.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count >= 3, parts[1] == "tables" else {
        throw DDSMCPError.validation("invalid resource URI: \(uri)")
    }
    return (String(parts[0]), String(parts[2]))
}

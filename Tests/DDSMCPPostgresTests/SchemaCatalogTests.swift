import Foundation
import Testing

@testable import DDSMCPPostgres

@Suite("SchemaCatalog")
struct SchemaCatalogTests {
    @Test("Lookup by schema and table")
    func lookup() {
        let catalog = SchemaCatalog(schemas: [
            PGSchema(
                name: "public",
                tables: [
                    PGTable(
                        name: "trade",
                        kind: "BASE TABLE",
                        columns: [
                            PGColumn(name: "id", dataType: "bigint", isNullable: false, ordinalPosition: 1)
                        ],
                        primaryKey: ["id"])
                ])
        ])
        #expect(catalog.table(schema: "public", name: "trade")?.name == "trade")
        #expect(catalog.table(schema: "public", name: "missing") == nil)
        #expect(catalog.table(schema: "missing", name: "trade") == nil)
    }

    @Test("Catalog round-trips through Codable")
    func codableRoundTrip() throws {
        let catalog = SchemaCatalog(schemas: [
            PGSchema(
                name: "public",
                tables: [
                    PGTable(
                        name: "trader",
                        kind: "BASE TABLE",
                        columns: [
                            PGColumn(name: "id", dataType: "bigint", isNullable: false, ordinalPosition: 1),
                            PGColumn(name: "name", dataType: "varchar", isNullable: true, ordinalPosition: 2),
                        ],
                        primaryKey: ["id"],
                        foreignKeys: [])
                ])
        ])
        let data = try JSONEncoder().encode(catalog)
        let restored = try JSONDecoder().decode(SchemaCatalog.self, from: data)
        #expect(restored == catalog)
    }
}

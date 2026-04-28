import Testing

@testable import DDSMCPPostgres

@Suite("StatementClassifier")
struct StatementClassifierTests {
    @Test(
        "Read-only statements pass",
        arguments: [
            "SELECT 1",
            "select * from t",
            "WITH cte AS (SELECT 1) SELECT * FROM cte",
            "VALUES (1, 2)",
            "TABLE t",
            "EXPLAIN SELECT 1",
            "EXPLAIN (FORMAT JSON) SELECT 1",
            "SHOW TIME ZONE",
            "  -- leading comment\n SELECT 1",
            "/* block */ SELECT 1",
            "SELECT ';'  -- trailing comment",
        ]
    )
    func readOnly(sql: String) {
        #expect(StatementClassifier.classify(sql) == .readOnly)
    }

    @Test(
        "Mutating / disallowed statements rejected",
        arguments: [
            "INSERT INTO t VALUES (1)",
            "UPDATE t SET x = 1",
            "DELETE FROM t",
            "TRUNCATE t",
            "DROP TABLE t",
            "CREATE TABLE t (id int)",
            "MERGE INTO t USING s ON t.id = s.id WHEN MATCHED THEN DELETE",
            "EXPLAIN ANALYZE SELECT 1",
            "EXPLAIN (ANALYZE) SELECT 1",
            "EXPLAIN (ANALYZE, FORMAT JSON) SELECT 1",
            "SELECT 1; DROP TABLE t",
            "",
            "  -- only comment",
        ]
    )
    func mutating(sql: String) {
        let classification = StatementClassifier.classify(sql)
        if case .readOnly = classification {
            Issue.record("expected mutating, got readOnly for: \(sql)")
        }
    }

    @Test("requireReadOnly throws on mutating SQL")
    func requireReadOnlyThrows() {
        #expect(throws: Error.self) {
            try StatementClassifier.requireReadOnly("DELETE FROM t")
        }
    }

    @Test("requireReadOnly returns silently on read-only SQL")
    func requireReadOnlyOK() throws {
        try StatementClassifier.requireReadOnly("SELECT 1")
    }
}

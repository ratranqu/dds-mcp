import MCP
import Testing

@testable import DDSMCPConfig
@testable import DDSMCPCore
@testable import DDSMCPPostgres

@Suite("ParameterBinding")
struct ParameterBindingTests {
    private func param(
        _ name: String,
        type: SavedQueryConfig.Parameter.DataType = .integer,
        required: Bool = true,
        default: String? = nil
    ) -> SavedQueryConfig.Parameter {
        SavedQueryConfig.Parameter(name: name, type: type, required: required, default: `default`)
    }

    @Test("Replaces :name with $N in source order")
    func replacesPlaceholders() throws {
        let q = try ParameterBinding.build(
            sql: "SELECT * FROM t WHERE a = :a AND b = :b",
            parameters: [param("a"), param("b")],
            arguments: ["a": .int(1), "b": .int(2)])
        #expect(q.sql == "SELECT * FROM t WHERE a = $1 AND b = $2")
        #expect(q.binds.count == 2)
    }

    @Test("Repeated placeholders share a single $N")
    func repeated() throws {
        let q = try ParameterBinding.build(
            sql: "SELECT * FROM t WHERE a = :a OR a + :a > 0",
            parameters: [param("a")],
            arguments: ["a": .int(7)])
        #expect(q.sql == "SELECT * FROM t WHERE a = $1 OR a + $1 > 0")
        #expect(q.binds.count == 1)
    }

    @Test("Strings inside literals are not substituted")
    func stringLiteralsIgnored() throws {
        let q = try ParameterBinding.build(
            sql: "SELECT ':notAParam' AS x, :real AS y",
            parameters: [param("real")],
            arguments: ["real": .int(1)])
        #expect(q.sql == "SELECT ':notAParam' AS x, $1 AS y")
    }

    @Test("Comments are skipped — only :real binds, :nope inside the comment doesn't")
    func commentsIgnored() throws {
        let q = try ParameterBinding.build(
            sql: """
                -- :nope
                SELECT * /* :alsoNope */ FROM t WHERE id = :real
                """,
            parameters: [param("real")],
            arguments: ["real": .int(1)])
        #expect(q.sql.contains("$1"))
        #expect(q.binds.count == 1)
        // Comments are passed through verbatim — only the :real outside the
        // comment is rewritten to $1.
        #expect(q.sql.contains("-- :nope"))
        #expect(q.sql.contains("/* :alsoNope */"))
    }

    @Test("Missing required parameter throws")
    func missingRequired() {
        #expect(throws: DDSMCPError.self) {
            _ = try ParameterBinding.build(
                sql: "SELECT :a",
                parameters: [param("a")],
                arguments: [:])
        }
    }

    @Test("Default is used when argument absent")
    func defaultUsed() throws {
        let q = try ParameterBinding.build(
            sql: "SELECT :a",
            parameters: [param("a", default: "42")],
            arguments: [:])
        #expect(q.binds.count == 1)
    }

    @Test("Wrong type rejected")
    func wrongType() {
        #expect(throws: DDSMCPError.self) {
            _ = try ParameterBinding.build(
                sql: "SELECT :a",
                parameters: [param("a", type: .integer)],
                arguments: ["a": .string("not-a-number")])
        }
    }

    @Test("Boolean coercion accepts true/false strings")
    func boolCoercion() throws {
        for raw in ["true", "false", "yes", "no", "1", "0"] {
            _ = try ParameterBinding.build(
                sql: "SELECT :flag",
                parameters: [param("flag", type: .boolean)],
                arguments: ["flag": .string(raw)])
        }
    }
}

import Benchmark
import Foundation

import DDSMCPConfig
import DDSMCPCore
import DDSMCPPostgres

let benchmarks: @Sendable () -> Void = {
    Benchmark.defaultConfiguration = .init(
        metrics: [.wallClock, .throughput, .mallocCountTotal],
        warmupIterations: 2,
        maxDuration: .seconds(2),
        thresholds: [.wallClock: .relaxed])

    // MARK: - StatementClassifier

    Benchmark("StatementClassifier.readOnly") { _ in
        for _ in 0..<1000 {
            blackHole(StatementClassifier.classify("SELECT id, name FROM trader WHERE id = $1"))
        }
    }

    Benchmark("StatementClassifier.mutating") { _ in
        for _ in 0..<1000 {
            blackHole(StatementClassifier.classify("DELETE FROM trader WHERE id = $1"))
        }
    }

    // MARK: - ParameterBinding

    let savedQuerySQL = """
        SELECT t.id, t.volume, t.price, t.timestamp, i.name AS instrument, v.name AS venue
        FROM trade t
        JOIN instrument i ON i.id = t.instrument_id
        JOIN venue v      ON v.id = i.venue_id
        WHERE t.trader_id = :traderId
        ORDER BY t.timestamp DESC
        LIMIT :limit
        """
    let savedQueryParams = [
        SavedQueryConfig.Parameter(name: "traderId", type: .integer),
        SavedQueryConfig.Parameter(name: "limit", type: .integer),
    ]

    Benchmark("ParameterBinding.build") { _ in
        for _ in 0..<1000 {
            blackHole(
                try ParameterBinding.build(
                    sql: savedQuerySQL,
                    parameters: savedQueryParams,
                    arguments: ["traderId": .int(1), "limit": .int(100)]))
        }
    }

    // MARK: - ACL evaluation

    let id = try! DatasourceID("trades")
    let acl = ACL(rules: [
        ACLRule(
            principal: PrincipalMatcher(anyGroup: ["traders"]),
            allow: [ACLGrant(datasource: id, tools: ["postgres.query", "postgres.list_tables"])])
    ])
    let principal = Principal(subject: "alice", groups: ["traders"])

    Benchmark("ACL.isAllowed") { _ in
        for _ in 0..<10_000 {
            blackHole(acl.isAllowed(principal: principal, datasource: id, tool: "postgres.query"))
        }
    }
}

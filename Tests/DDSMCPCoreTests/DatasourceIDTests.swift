import Testing

@testable import DDSMCPCore

@Suite("DatasourceID")
struct DatasourceIDTests {
    @Test("Accepts well-formed identifiers")
    func acceptsValid() throws {
        let cases = ["a", "trades", "trades-prod", "trades_prod", "T1", "a1234567890"]
        for raw in cases {
            #expect(try DatasourceID(raw).rawValue == raw)
        }
    }

    @Test(
        "Rejects malformed identifiers",
        arguments: [
            "",
            "1trades",
            "-trades",
            "_trades",
            "trades.prod",
            "trades prod",
            "tradés",
            String(repeating: "a", count: 65),
        ]
    )
    func rejectsInvalid(raw: String) {
        #expect(throws: DDSMCPError.self) {
            _ = try DatasourceID(raw)
        }
    }
}

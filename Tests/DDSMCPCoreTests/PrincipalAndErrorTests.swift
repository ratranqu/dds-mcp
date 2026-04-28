import Foundation
import Testing

@testable import DDSMCPCore

@Suite("Principal & error mapping")
struct PrincipalAndErrorTests {
    @Test("local principal has no claims")
    func localHasNoClaims() {
        #expect(Principal.local.subject == nil)
        #expect(Principal.local.scopes.isEmpty)
        #expect(Principal.local.groups.isEmpty)
    }

    @Test(
        "DDSMCPError maps to outcome",
        arguments: [
            (DDSMCPError.unauthorized("x"), CallOutcome.unauthorized),
            (DDSMCPError.forbidden("x"), CallOutcome.forbidden),
            (DDSMCPError.notFound("x"), CallOutcome.notFound),
            (DDSMCPError.validation("x"), CallOutcome.validation),
            (DDSMCPError.timeout("x"), CallOutcome.timeout),
            (DDSMCPError.limitExceeded("x"), CallOutcome.limitExceeded),
            (DDSMCPError.upstream("x"), CallOutcome.upstream),
            (DDSMCPError.internal("x"), CallOutcome.error),
        ]
    )
    func errorMapping(error: DDSMCPError, expected: CallOutcome) {
        #expect(CallOutcome(error: error) == expected)
    }

    @Test("Non-DDSMCPError maps to .error")
    func unknownErrorMaps() {
        struct Other: Error {}
        #expect(CallOutcome(error: Other()) == .error)
    }

    @Test("DatasourceMode rawValue is stable")
    func modeRawValue() {
        #expect(DatasourceMode.readOnly.rawValue == "read-only")
        #expect(DatasourceMode.readWrite.rawValue == "read-write")
    }

    @Test("DatasourceKind decodes from string")
    func kindCodable() throws {
        let json = "\"postgres\""
        let kind = try JSONDecoder().decode(DatasourceKind.self, from: Data(json.utf8))
        #expect(kind == .postgres)
    }
}

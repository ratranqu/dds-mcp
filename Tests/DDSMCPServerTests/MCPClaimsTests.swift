import Foundation
import Testing

@testable import DDSMCPServer

@Suite("MCPClaims principal extraction")
struct MCPClaimsTests {
    @Test("scope (space-delimited) and scp (array) merge")
    func scopeMerge() throws {
        let json = """
            {
              "iss": "https://idp.example",
              "aud": "dds-mcp",
              "sub": "alice",
              "exp": \(Int(Date().timeIntervalSince1970) + 3600),
              "scope": "mcp.read mcp.write",
              "scp": ["mcp.admin"]
            }
            """
        let claims = try JSONDecoder().decode(MCPClaims.self, from: Data(json.utf8))
        #expect(claims.allScopes == ["mcp.read", "mcp.write", "mcp.admin"])
    }

    @Test("groups claim populates principal.groups")
    func groupsClaim() throws {
        let json = """
            {
              "iss": "i",
              "aud": "a",
              "sub": "alice",
              "exp": \(Int(Date().timeIntervalSince1970) + 3600),
              "groups": ["traders", "ops"]
            }
            """
        let claims = try JSONDecoder().decode(MCPClaims.self, from: Data(json.utf8))
        let p = claims.principal(groupsClaim: "groups")
        #expect(p.groups == ["traders", "ops"])
        #expect(p.subject == "alice")
    }

    @Test("falls back to roles when groupsClaim is unset")
    func rolesFallback() throws {
        let json = """
            {
              "iss": "i",
              "aud": "a",
              "sub": "alice",
              "exp": \(Int(Date().timeIntervalSince1970) + 3600),
              "roles": ["admin"]
            }
            """
        let claims = try JSONDecoder().decode(MCPClaims.self, from: Data(json.utf8))
        let p = claims.principal(groupsClaim: "groups")
        #expect(p.groups == ["admin"])
    }
}

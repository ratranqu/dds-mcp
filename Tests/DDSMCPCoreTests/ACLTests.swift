import Testing

@testable import DDSMCPCore

@Suite("ACL evaluation")
struct ACLTests {
    private func id(_ raw: String) -> DatasourceID {
        // swift-format-ignore: NeverUseForceTry — test-only convenience.
        try! DatasourceID(raw)
    }

    @Test("Empty ACL denies everything")
    func emptyDenies() {
        let acl = ACL(rules: [])
        let alice = Principal(subject: "alice", scopes: [], groups: ["admin"])
        #expect(!acl.isAllowed(principal: alice, datasource: id("trades"), tool: "postgres.query"))
    }

    @Test("Empty matcher denies (no accidental world-readable)")
    func emptyMatcherDenies() {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(),
                allow: [ACLGrant(datasource: id("trades"), tools: ["*"])])
        ])
        let alice = Principal(subject: "alice")
        #expect(!acl.isAllowed(principal: alice, datasource: id("trades"), tool: "postgres.query"))
    }

    @Test("Subject-based grant works")
    func subjectGrant() {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(subject: "alice"),
                allow: [ACLGrant(datasource: id("trades"), tools: ["postgres.query"])])
        ])
        let alice = Principal(subject: "alice")
        let bob = Principal(subject: "bob")
        #expect(acl.isAllowed(principal: alice, datasource: id("trades"), tool: "postgres.query"))
        #expect(!acl.isAllowed(principal: bob, datasource: id("trades"), tool: "postgres.query"))
        #expect(!acl.isAllowed(principal: alice, datasource: id("trades"), tool: "postgres.execute"))
    }

    @Test("Wildcard matches every tool")
    func wildcardTools() {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(scopes: ["mcp.admin"]),
                allow: [ACLGrant(datasource: id("trades"), tools: ["*"])])
        ])
        let admin = Principal(subject: "x", scopes: ["mcp.admin"])
        #expect(acl.isAllowed(principal: admin, datasource: id("trades"), tool: "any-tool"))
    }

    @Test("Group matcher is OR across configured groups")
    func groupMatcher() {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(anyGroup: ["traders", "ops"]),
                allow: [ACLGrant(datasource: id("trades"), tools: ["postgres.query"])])
        ])
        let trader = Principal(subject: "t", groups: ["traders"])
        let ops = Principal(subject: "o", groups: ["ops"])
        let outsider = Principal(subject: "x", groups: ["other"])
        #expect(acl.isAllowed(principal: trader, datasource: id("trades"), tool: "postgres.query"))
        #expect(acl.isAllowed(principal: ops, datasource: id("trades"), tool: "postgres.query"))
        #expect(!acl.isAllowed(principal: outsider, datasource: id("trades"), tool: "postgres.query"))
    }

    @Test("Scopes are AND across required set")
    func scopeMatcherIsAnd() {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(scopes: ["mcp.read", "mcp.write"]),
                allow: [ACLGrant(datasource: id("trades"), tools: ["*"])])
        ])
        let r = Principal(subject: "r", scopes: ["mcp.read"])
        let rw = Principal(subject: "rw", scopes: ["mcp.read", "mcp.write"])
        #expect(!acl.isAllowed(principal: r, datasource: id("trades"), tool: "anything"))
        #expect(acl.isAllowed(principal: rw, datasource: id("trades"), tool: "anything"))
    }

    @Test("Local stdio matcher matches the local principal only")
    func localMatcher() {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(localDev: true),
                allow: [ACLGrant(datasource: id("trades"), tools: ["*"])])
        ])
        #expect(acl.isAllowed(principal: .local, datasource: id("trades"), tool: "any"))
        let alice = Principal(subject: "alice")
        #expect(!acl.isAllowed(principal: alice, datasource: id("trades"), tool: "any"))
    }

    @Test("Datasource isolation — grant to one ds doesn't leak to another")
    func datasourceIsolation() {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(subject: "alice"),
                allow: [ACLGrant(datasource: id("trades"), tools: ["*"])])
        ])
        let alice = Principal(subject: "alice")
        #expect(acl.isAllowed(principal: alice, datasource: id("trades"), tool: "x"))
        #expect(!acl.isAllowed(principal: alice, datasource: id("ops"), tool: "x"))
    }

    @Test("visibleTools filters the input list to allowed pairs")
    func visibleToolsFilters() {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(subject: "alice"),
                allow: [ACLGrant(datasource: id("trades"), tools: ["postgres.query"])])
        ])
        let alice = Principal(subject: "alice")
        let registered: [(datasource: DatasourceID, tool: String)] = [
            (id("trades"), "postgres.query"),
            (id("trades"), "postgres.execute"),
            (id("ops"), "postgres.query"),
        ]
        let visible = acl.visibleTools(for: alice, among: registered)
        #expect(visible.count == 1)
        #expect(visible[0].datasource == id("trades"))
        #expect(visible[0].tool == "postgres.query")
    }
}

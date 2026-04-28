import MCP
import Testing

@testable import DDSMCPCore

@Suite("ResourceRegistry")
struct ResourceRegistryTests {
    private func id(_ raw: String) -> DatasourceID {
        // swift-format-ignore: NeverUseForceTry — test-only convenience.
        try! DatasourceID(raw)
    }

    private func ctx(_ principal: Principal) -> DDSRequestContext {
        DDSRequestContext(principal: principal, transport: "test")
    }

    @Test("Register concrete resource and list")
    func registerConcrete() async {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(subject: "alice"),
                allow: [ACLGrant(datasource: id("trades"), tools: ["schema"])])
        ])
        let registry = ResourceRegistry(acl: acl)
        let descriptor = Resource(
            name: "trades schema", uri: "postgres://trades/schema")
        await registry.register(
            RegisteredResource(
                datasource: id("trades"),
                name: "schema",
                descriptor: descriptor,
                matches: { $0 == "postgres://trades/schema" },
                handler: { uri, _ in
                    [Resource.Content.text("ok", uri: uri)]
                }))
        let alice = Principal(subject: "alice")
        let listed = await registry.list(for: alice)
        #expect(listed.count == 1)
        #expect(listed[0].uri == "postgres://trades/schema")
    }

    @Test("read returns handler contents on match")
    func readMatches() async throws {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(localDev: true),
                allow: [ACLGrant(datasource: id("trades"), tools: ["sample"])])
        ])
        let registry = ResourceRegistry(acl: acl)
        await registry.register(
            RegisteredResource(
                datasource: id("trades"),
                name: "sample",
                template: Resource.Template(
                    uriTemplate: "postgres://trades/sample/{table}", name: "sample"),
                matches: { $0.hasPrefix("postgres://trades/sample/") },
                handler: { uri, _ in [Resource.Content.text(uri, uri: uri)] }))

        let contents = try await registry.read(
            uri: "postgres://trades/sample/trader",
            context: ctx(Principal.local))
        #expect(contents.count == 1)
        #expect(contents[0].text == "postgres://trades/sample/trader")
    }

    @Test("read throws notFound when no resource matches")
    func notFound() async {
        let registry = ResourceRegistry(acl: ACL(rules: []))
        await #expect(throws: DDSMCPError.self) {
            _ = try await registry.read(uri: "x://y", context: ctx(Principal.local))
        }
    }

    @Test("read throws forbidden when ACL denies")
    func forbidden() async {
        let registry = ResourceRegistry(acl: ACL(rules: []))
        await registry.register(
            RegisteredResource(
                datasource: id("trades"),
                name: "schema",
                descriptor: Resource(name: "x", uri: "x://y"),
                matches: { $0 == "x://y" },
                handler: { _, _ in [] }))
        await #expect(throws: DDSMCPError.self) {
            _ = try await registry.read(uri: "x://y", context: ctx(Principal.local))
        }
    }
}

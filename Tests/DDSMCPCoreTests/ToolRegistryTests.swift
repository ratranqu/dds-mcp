import MCP
import Testing

@testable import DDSMCPCore

@Suite("ToolRegistry")
struct ToolRegistryTests {
    private func id(_ raw: String) -> DatasourceID {
        // swift-format-ignore: NeverUseForceTry — test-only convenience.
        try! DatasourceID(raw)
    }

    private func tool(_ name: String) -> Tool {
        Tool(name: name, description: "test", inputSchema: .object([:]))
    }

    private func ctx(_ principal: Principal) -> DDSRequestContext {
        DDSRequestContext(principal: principal, transport: "test")
    }

    @Test("Register and list visible tools")
    func registerAndList() async throws {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(subject: "alice"),
                allow: [ACLGrant(datasource: id("trades"), tools: ["postgres.query"])])
        ])
        let registry = ToolRegistry(acl: acl)
        try await registry.register(
            RegisteredTool(datasource: id("trades"), tool: tool("postgres.query")) { _, _ in
                CallTool.Result(content: [.text(text: "ok", annotations: nil, _meta: nil)])
            })
        try await registry.register(
            RegisteredTool(datasource: id("trades"), tool: tool("postgres.execute")) { _, _ in
                CallTool.Result()
            })

        let alice = Principal(subject: "alice")
        let listed = await registry.list(for: alice)
        #expect(listed.count == 1)
        #expect(listed[0].name == "postgres.query")
    }

    @Test("Duplicate registration throws")
    func duplicateThrows() async throws {
        let registry = ToolRegistry(acl: ACL(rules: []))
        try await registry.register(
            RegisteredTool(datasource: id("trades"), tool: tool("t1")) { _, _ in CallTool.Result() })
        await #expect(throws: DDSMCPError.self) {
            try await registry.register(
                RegisteredTool(datasource: id("trades"), tool: tool("t1")) { _, _ in CallTool.Result() })
        }
    }

    @Test("Call dispatches to handler")
    func callDispatches() async throws {
        let acl = ACL(rules: [
            ACLRule(
                principal: PrincipalMatcher(subject: "alice"),
                allow: [ACLGrant(datasource: id("trades"), tools: ["echo"])])
        ])
        let registry = ToolRegistry(acl: acl)
        try await registry.register(
            RegisteredTool(datasource: id("trades"), tool: tool("echo")) { args, _ in
                let text = args?["text"]?.stringValue ?? ""
                return CallTool.Result(content: [.text(text: text, annotations: nil, _meta: nil)])
            })

        let result = try await registry.call(
            name: "echo",
            arguments: ["text": .string("hello")],
            context: ctx(Principal(subject: "alice")))
        guard case let .text(text, _, _) = result.content.first else {
            Issue.record("expected text content")
            return
        }
        #expect(text == "hello")
    }

    @Test("Forbidden when ACL denies")
    func forbidden() async throws {
        let registry = ToolRegistry(acl: ACL(rules: []))
        try await registry.register(
            RegisteredTool(datasource: id("trades"), tool: tool("t")) { _, _ in CallTool.Result() })
        await #expect(throws: DDSMCPError.self) {
            _ = try await registry.call(name: "t", arguments: nil, context: ctx(Principal(subject: "x")))
        }
    }

    @Test("Not found when tool name is unknown")
    func notFound() async throws {
        let registry = ToolRegistry(acl: ACL(rules: []))
        await #expect(throws: DDSMCPError.self) {
            _ = try await registry.call(name: "missing", arguments: nil, context: ctx(Principal.local))
        }
    }
}

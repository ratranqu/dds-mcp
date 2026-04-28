import Foundation
import Logging
import MCP

import DDSMCPCore

/// Wires an MCP ``Server`` to ``ToolRegistry`` and ``ResourceRegistry``,
/// installing handlers for `tools/list`, `tools/call`, `resources/list`,
/// `resources/templates/list`, and `resources/read`.
///
/// The handlers read the originating principal from
/// ``PrincipalContext/current`` (set by the transport adapter) and apply
/// ACL via the registries.
public enum MCPServerSetup {
    public static func register(
        server: Server,
        tools: ToolRegistry,
        resources: ResourceRegistry,
        logger: Logger
    ) async {
        await server.withMethodHandler(ListTools.self) { _ in
            let principal = currentPrincipal()
            let list = await tools.list(for: principal)
            return ListTools.Result(tools: list)
        }
        .withMethodHandler(CallTool.self) { params in
            let principal = currentPrincipal()
            let context = DDSRequestContext(
                principal: principal,
                requestID: nil,
                transport: PrincipalContext.transport)
            do {
                return try await tools.call(
                    name: params.name,
                    arguments: params.arguments,
                    context: context)
            } catch let error as DDSMCPError {
                throw mapToMCPError(error)
            }
        }
        .withMethodHandler(ListResources.self) { _ in
            let principal = currentPrincipal()
            let list = await resources.list(for: principal)
            return ListResources.Result(resources: list)
        }
        .withMethodHandler(ListResourceTemplates.self) { _ in
            let principal = currentPrincipal()
            let list = await resources.listTemplates(for: principal)
            return ListResourceTemplates.Result(templates: list)
        }
        .withMethodHandler(ReadResource.self) { params in
            let principal = currentPrincipal()
            let context = DDSRequestContext(
                principal: principal,
                requestID: nil,
                transport: PrincipalContext.transport)
            do {
                let contents = try await resources.read(uri: params.uri, context: context)
                return ReadResource.Result(contents: contents)
            } catch let error as DDSMCPError {
                throw mapToMCPError(error)
            }
        }
    }

    /// The principal of the currently-running task, defaulting to ``Principal/local``
    /// when none is bound (e.g. in test code that bypasses the transport).
    static func currentPrincipal() -> Principal {
        PrincipalContext.current ?? .local
    }

    /// Translates a ``DDSMCPError`` to the MCP SDK's ``MCPError`` so the
    /// JSON-RPC response carries an appropriate code and message.
    static func mapToMCPError(_ error: DDSMCPError) -> MCPError {
        switch error {
        case .unauthorized(let m): return .invalidRequest(m)
        case .forbidden(let m): return .invalidRequest(m)
        case .notFound(let m): return .invalidParams(m)
        case .validation(let m): return .invalidParams(m)
        case .timeout(let m): return .internalError(m)
        case .limitExceeded(let m): return .invalidParams(m)
        case .upstream(let m): return .internalError(m)
        case .internal(let m): return .internalError(m)
        }
    }
}

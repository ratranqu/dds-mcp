import Foundation
import Logging
import MCP
import ServiceLifecycle

import DDSMCPCore

/// stdio-fronted MCP service for local development.
///
/// Binds ``PrincipalContext/$current`` to ``Principal/local`` for the
/// lifetime of the service. There is no authentication on the stdio
/// transport — it is intended for one-user local CLI usage. ACL rules
/// matching the local principal must use ``PrincipalMatcher/localDev``.
public struct StdioMCPService: Service {
    public let server: Server
    public let transport: any Transport
    public let logger: Logger

    public init(server: Server, transport: any Transport, logger: Logger) {
        self.server = server
        self.transport = transport
        self.logger = logger
    }

    public func run() async throws {
        try await PrincipalContext.$current.withValue(.local) {
            try await PrincipalContext.$transport.withValue("stdio") {
                try await server.start(transport: transport)
                await server.waitUntilCompleted()
            }
        }
    }
}

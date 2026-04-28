import AsyncHTTPClient
import Foundation
import Hummingbird
import HTTPTypes
import Logging
import MCP
import NIOCore
import NIOFoundationCompat
import ServiceLifecycle

import DDSMCPCore
import DDSMCPConfig

/// HTTP-fronted MCP service.
///
/// Owns the SDK's ``StatefulHTTPServerTransport`` and a Hummingbird
/// ``Application`` that exposes:
///
/// - `/mcp` (POST/GET/DELETE) — the MCP Streamable HTTP endpoint
/// - `GET /.well-known/oauth-protected-resource` — RFC 9728 metadata
/// - `GET /healthz`, `GET /readyz` — liveness / readiness probes
///
/// Each `/mcp` request is authenticated, the resulting ``Principal`` is
/// bound to ``PrincipalContext/$current``, and the SDK transport handles
/// the JSON-RPC dispatch.
public struct HTTPMCPService: Service {
    public struct Dependencies: Sendable {
        public let server: Server
        public let transport: StatefulHTTPServerTransport
        public let oauth: OAuthValidator?
        public let metadata: OAuthProtectedResourceMetadata
        public let resourceMetadataURL: String
        public let httpConfig: ServerConfig.HTTP
        public let logger: Logger
        public let healthCheck: @Sendable () async -> Bool
        public let readyCheck: @Sendable () async -> Bool

        public init(
            server: Server,
            transport: StatefulHTTPServerTransport,
            oauth: OAuthValidator?,
            metadata: OAuthProtectedResourceMetadata,
            resourceMetadataURL: String,
            httpConfig: ServerConfig.HTTP,
            logger: Logger,
            healthCheck: @escaping @Sendable () async -> Bool,
            readyCheck: @escaping @Sendable () async -> Bool
        ) {
            self.server = server
            self.transport = transport
            self.oauth = oauth
            self.metadata = metadata
            self.resourceMetadataURL = resourceMetadataURL
            self.httpConfig = httpConfig
            self.logger = logger
            self.healthCheck = healthCheck
            self.readyCheck = readyCheck
        }
    }

    private let deps: Dependencies

    public init(_ deps: Dependencies) {
        self.deps = deps
    }

    public func run() async throws {
        try await deps.server.start(transport: deps.transport)
        let app = try await buildApplication()
        try await app.runService()
    }

    private func buildApplication() async throws -> some ApplicationProtocol {
        let router = Router()
        router.add(middleware: LogRequestsMiddleware(.info))

        let metadataData = try JSONEncoder().encode(deps.metadata)
        let metadataString = String(data: metadataData, encoding: .utf8) ?? "{}"
        router.get("/.well-known/oauth-protected-resource") { _, _ -> Response in
            var headers = HTTPFields()
            headers[.contentType] = "application/json"
            return Response(
                status: .ok,
                headers: headers,
                body: ResponseBody(byteBuffer: ByteBuffer(string: metadataString)))
        }
        let healthCheck = deps.healthCheck
        let readyCheck = deps.readyCheck
        router.get("/healthz") { _, _ -> Response in
            await healthCheck() ? Response(status: .ok) : Response(status: .serviceUnavailable)
        }
        router.get("/readyz") { _, _ -> Response in
            await readyCheck() ? Response(status: .ok) : Response(status: .serviceUnavailable)
        }

        let transport = deps.transport
        let oauth = deps.oauth
        let logger = deps.logger
        let resourceMetadataURL = deps.resourceMetadataURL
        for method in [HTTPRequest.Method.post, .get, .delete] {
            router.on("/mcp", method: method) { request, _ -> Response in
                try await handleMCP(
                    request: request,
                    transport: transport,
                    oauth: oauth,
                    resourceMetadataURL: resourceMetadataURL,
                    logger: logger)
            }
        }

        return Application(
            router: router,
            configuration: ApplicationConfiguration(
                address: .hostname(deps.httpConfig.bind, port: deps.httpConfig.port),
                serverName: "dds-mcp"),
            logger: deps.logger)
    }
}

/// Handles a single `/mcp` request: authenticates, dispatches via the SDK
/// transport, and converts the response back to a Hummingbird response.
func handleMCP(
    request: Request,
    transport: StatefulHTTPServerTransport,
    oauth: OAuthValidator?,
    resourceMetadataURL: String,
    logger: Logger
) async throws -> Response {
    let buffer = try await request.body.collect(upTo: 16 * 1024 * 1024)
    let bodyData = Data(buffer: buffer)

    var headers: [String: String] = [:]
    for field in request.headers {
        headers[field.name.canonicalName] = field.value
    }

    let mcpRequest = MCP.HTTPRequest(
        method: request.method.rawValue,
        headers: headers,
        body: bodyData.isEmpty ? nil : bodyData,
        path: request.uri.path)

    let principal: Principal
    if let oauth {
        guard let auth = headers["authorization"] else {
            return unauthorizedResponse(metadataURL: resourceMetadataURL)
        }
        do {
            principal = try await oauth.validate(authorizationHeader: auth)
        } catch let error as DDSMCPError {
            logger.info("oauth rejected", metadata: ["error": .string("\(error)")])
            switch error {
            case .forbidden:
                return forbiddenResponse(error: "insufficient_scope")
            default:
                return unauthorizedResponse(metadataURL: resourceMetadataURL)
            }
        } catch {
            logger.info("oauth rejected", metadata: ["error": .string("\(error)")])
            return unauthorizedResponse(metadataURL: resourceMetadataURL)
        }
    } else {
        principal = .local
    }

    let mcpResponse = await PrincipalContext.$current.withValue(principal) {
        await PrincipalContext.$transport.withValue("http") {
            await transport.handleRequest(mcpRequest)
        }
    }
    return convert(mcpResponse: mcpResponse)
}

func convert(mcpResponse: MCP.HTTPResponse) -> Response {
    var headers = HTTPFields()
    for (key, value) in mcpResponse.headers {
        if let name = HTTPField.Name(key) { headers[name] = value }
    }
    switch mcpResponse {
    case .accepted:
        return Response(status: .accepted, headers: headers, body: ResponseBody())
    case .ok:
        return Response(status: .ok, headers: headers, body: ResponseBody())
    case .data(let data, _):
        return Response(
            status: .ok, headers: headers,
            body: ResponseBody(byteBuffer: ByteBuffer(bytes:data)))
    case .stream(let asyncStream, _):
        let body = ResponseBody { writer in
            for try await chunk in asyncStream {
                try await writer.write(ByteBuffer(bytes:chunk))
            }
            try await writer.finish(nil)
        }
        return Response(status: .ok, headers: headers, body: body)
    case .error(let statusCode, _, _, _):
        return Response(
            status: HTTPResponse.Status(code: statusCode),
            headers: headers,
            body: ResponseBody(byteBuffer: ByteBuffer(bytes:mcpResponse.bodyData ?? Data())))
    }
}

func unauthorizedResponse(metadataURL: String) -> Response {
    var headers = HTTPFields()
    headers[.wwwAuthenticate] =
        "Bearer resource_metadata=\"\(metadataURL.replacingOccurrences(of: "\"", with: "\\\""))\""
    headers[.contentType] = "application/json"
    let body = ByteBuffer(
        string: #"{"jsonrpc":"2.0","error":{"code":-32600,"message":"Unauthorized"},"id":null}"#)
    return Response(status: .unauthorized, headers: headers, body: ResponseBody(byteBuffer: body))
}

func forbiddenResponse(error: String) -> Response {
    var headers = HTTPFields()
    headers[.contentType] = "application/json"
    let body = ByteBuffer(
        string:
            #"{"jsonrpc":"2.0","error":{"code":-32603,"message":"Forbidden: \#(error)"},"id":null}"#)
    return Response(status: .forbidden, headers: headers, body: ResponseBody(byteBuffer: body))
}

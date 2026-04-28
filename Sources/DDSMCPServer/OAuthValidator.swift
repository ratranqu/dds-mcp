import AsyncHTTPClient
import Foundation
import JWTKit
import Logging

import DDSMCPCore
import DDSMCPConfig

/// Validates OAuth 2.1 bearer tokens and derives a ``Principal``.
///
/// The dds-mcp server is exclusively a *resource* server — it never issues
/// tokens itself. This validator:
///
/// 1. Parses the `Authorization: Bearer <token>` header.
/// 2. Verifies the token's signature against the configured issuer's JWKS
///    (cached + TTL-refreshed by ``JWKSCache``).
/// 3. Verifies `iss`, `aud`, and `exp` (and `nbf` if present).
/// 4. Verifies any required scopes from ``OAuthConfig/requiredScopes``.
/// 5. Builds a ``Principal`` from `sub`, scopes, and the configured
///    ``OAuthConfig/groupsClaim`` (with `roles` as a fallback).
public struct OAuthValidator: Sendable {
    public let config: OAuthConfig
    public let cache: JWKSCache
    public let logger: Logger

    public init(config: OAuthConfig, cache: JWKSCache, logger: Logger) {
        self.config = config
        self.cache = cache
        self.logger = logger
    }

    /// Validates `header` (the full `Authorization` header value) and
    /// returns the corresponding ``Principal``.
    public func validate(authorizationHeader header: String) async throws -> Principal {
        let token = try parseBearer(header)
        let keys = try await cache.keys()
        let claims: MCPClaims
        do {
            claims = try await keys.verify(token, as: MCPClaims.self)
        } catch let error as DDSMCPError {
            throw error
        } catch {
            throw DDSMCPError.unauthorized("token verification failed: \(error)")
        }
        guard claims.iss.value == config.issuerURL else {
            throw DDSMCPError.unauthorized("token issuer mismatch")
        }
        do {
            try claims.aud.verifyIntendedAudience(includes: config.audience)
        } catch {
            throw DDSMCPError.unauthorized("token audience mismatch")
        }
        let principal = claims.principal(groupsClaim: config.groupsClaim)
        if !config.requiredScopes.isEmpty,
            !config.requiredScopes.isSubset(of: principal.scopes)
        {
            throw DDSMCPError.forbidden(
                "token missing required scopes \(config.requiredScopes.subtracting(principal.scopes))"
            )
        }
        return principal
    }

    /// Parses a `Bearer <token>` header.
    private func parseBearer(_ header: String) throws -> String {
        let trimmed = header.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard parts.count == 2 else {
            throw DDSMCPError.unauthorized("authorization header must be 'Bearer <token>'")
        }
        guard String(parts[0]).caseInsensitiveCompare("Bearer") == .orderedSame else {
            throw DDSMCPError.unauthorized("authorization scheme must be Bearer")
        }
        let token = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            throw DDSMCPError.unauthorized("bearer token is empty")
        }
        return token
    }
}

/// The RFC 9728 *Protected Resource Metadata* document served at
/// `/.well-known/oauth-protected-resource`.
public struct OAuthProtectedResourceMetadata: Sendable, Codable {
    public let resource: String
    public let authorization_servers: [String]
    public let scopes_supported: [String]?
    public let bearer_methods_supported: [String]

    public init(
        resource: String,
        authorizationServers: [String],
        scopesSupported: [String]? = nil
    ) {
        self.resource = resource
        self.authorization_servers = authorizationServers
        self.scopes_supported = scopesSupported
        self.bearer_methods_supported = ["header"]
    }
}

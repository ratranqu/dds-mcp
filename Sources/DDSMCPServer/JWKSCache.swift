import AsyncHTTPClient
import Foundation
import JWTKit
import Logging
import NIOCore

import DDSMCPCore

/// Periodically-refreshed JWKS cache used by ``OAuthValidator``.
///
/// The cache is loaded lazily on first use. Refreshes happen synchronously
/// when the cache is older than the configured TTL — there is no background
/// refresher because we'd rather fail a single request than serve verifying
/// against a stale key after a key rotation.
public actor JWKSCache {
    public struct Configuration: Sendable {
        public let jwksURL: URL
        public let refreshTTL: Duration
        public init(jwksURL: URL, refreshTTL: Duration) {
            self.jwksURL = jwksURL
            self.refreshTTL = refreshTTL
        }
    }

    private let configuration: Configuration
    private let httpClient: HTTPClient
    private let logger: Logger
    private var keyCollection: JWTKeyCollection?
    private var loadedAt: ContinuousClock.Instant?
    private var inFlight: Task<JWTKeyCollection, any Error>?

    public init(configuration: Configuration, httpClient: HTTPClient, logger: Logger) {
        self.configuration = configuration
        self.httpClient = httpClient
        self.logger = logger
    }

    /// Returns the current key collection, refreshing if it's older than the TTL.
    public func keys() async throws -> JWTKeyCollection {
        if let collection = keyCollection, let loadedAt,
            ContinuousClock.now - loadedAt < configuration.refreshTTL
        {
            return collection
        }
        if let inFlight { return try await inFlight.value }
        let task = Task<JWTKeyCollection, any Error> { [self] in
            try await self.fetchAndStore()
        }
        inFlight = task
        defer { inFlight = nil }
        return try await task.value
    }

    /// Force a refresh on next call.
    public func invalidate() {
        keyCollection = nil
        loadedAt = nil
    }

    private func fetchAndStore() async throws -> JWTKeyCollection {
        var request = HTTPClientRequest(url: configuration.jwksURL.absoluteString)
        request.method = .GET
        request.headers.add(name: "Accept", value: "application/json")
        let response = try await httpClient.execute(request, timeout: .seconds(10))
        guard response.status == .ok else {
            throw DDSMCPError.upstream("JWKS fetch returned HTTP \(response.status.code)")
        }
        let body = try await response.body.collect(upTo: 1 * 1024 * 1024)
        let json = String(buffer: body)
        let collection = JWTKeyCollection()
        _ = try await collection.add(jwksJSON: json)
        keyCollection = collection
        loadedAt = ContinuousClock.now
        logger.info(
            "JWKS refreshed",
            metadata: ["url": .string(configuration.jwksURL.absoluteString)])
        return collection
    }
}

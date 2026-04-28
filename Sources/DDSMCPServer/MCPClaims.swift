import Foundation
import JWTKit

import DDSMCPCore
import DDSMCPConfig

/// JWT payload type used by ``OAuthValidator``.
///
/// The MCP authorization spec requires the resource server to validate
/// `iss`, `aud`, and `exp`. Scopes are read from the OAuth `scope` claim
/// (space-separated string per RFC 8693 §4) or `scp` (an array, per Azure AD
/// convention). Groups/roles are read from the configured ``OAuthConfig/groupsClaim``,
/// falling back to `roles`.
public struct MCPClaims: JWTPayload {
    public let iss: IssuerClaim
    public let aud: AudienceClaim
    public let sub: SubjectClaim
    public let exp: ExpirationClaim
    public let nbf: NotBeforeClaim?
    public let iat: IssuedAtClaim?

    /// Raw `scope` string, if present. RFC 8693 says space-separated scopes.
    public let scope: String?
    /// Alternative `scp` array form (Azure AD).
    public let scp: [String]?

    /// Generic claim bag for `groups` / `roles` etc.
    public let extra: [String: ClaimValue]

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        guard let issKey = DynamicCodingKey(stringValue: "iss"),
            let audKey = DynamicCodingKey(stringValue: "aud"),
            let subKey = DynamicCodingKey(stringValue: "sub"),
            let expKey = DynamicCodingKey(stringValue: "exp")
        else { throw DDSMCPError.internal("dynamic key construction failed") }

        self.iss = try container.decode(IssuerClaim.self, forKey: issKey)
        self.aud = try container.decode(AudienceClaim.self, forKey: audKey)
        self.sub = try container.decode(SubjectClaim.self, forKey: subKey)
        self.exp = try container.decode(ExpirationClaim.self, forKey: expKey)
        self.nbf =
            DynamicCodingKey(stringValue: "nbf").flatMap {
                try? container.decodeIfPresent(NotBeforeClaim.self, forKey: $0)
            } ?? nil
        self.iat =
            DynamicCodingKey(stringValue: "iat").flatMap {
                try? container.decodeIfPresent(IssuedAtClaim.self, forKey: $0)
            } ?? nil
        self.scope =
            DynamicCodingKey(stringValue: "scope").flatMap {
                try? container.decodeIfPresent(String.self, forKey: $0)
            } ?? nil
        self.scp =
            DynamicCodingKey(stringValue: "scp").flatMap {
                try? container.decodeIfPresent([String].self, forKey: $0)
            } ?? nil
        var bag: [String: ClaimValue] = [:]
        for key in container.allKeys {
            switch key.stringValue {
            case "iss", "aud", "sub", "exp", "nbf", "iat", "scope", "scp":
                continue
            default:
                if let v = try? container.decode(ClaimValue.self, forKey: key) {
                    bag[key.stringValue] = v
                }
            }
        }
        self.extra = bag
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(iss, forKey: DynamicCodingKey("iss"))
        try container.encode(aud, forKey: DynamicCodingKey("aud"))
        try container.encode(sub, forKey: DynamicCodingKey("sub"))
        try container.encode(exp, forKey: DynamicCodingKey("exp"))
        if let nbf { try container.encode(nbf, forKey: DynamicCodingKey("nbf")) }
        if let iat { try container.encode(iat, forKey: DynamicCodingKey("iat")) }
        if let scope { try container.encode(scope, forKey: DynamicCodingKey("scope")) }
        if let scp { try container.encode(scp, forKey: DynamicCodingKey("scp")) }
        for (k, v) in extra {
            try container.encode(v, forKey: DynamicCodingKey(k))
        }
    }

    /// Verifies the standard JWT-time claims. Audience and issuer are
    /// verified by ``OAuthValidator`` because the configuration values
    /// aren't known to the payload type.
    public func verify(using algorithm: some JWTAlgorithm) async throws {
        try exp.verifyNotExpired()
        if let nbf {
            // ``NotBeforeClaim`` does not expose a direct verifier in JWTKit
            // 5.x, so we check by hand.
            if nbf.value > Date() {
                throw DDSMCPError.unauthorized("token not yet valid")
            }
        }
    }

    /// Returns the union of `scope` (space-split) and `scp` arrays.
    public var allScopes: Set<String> {
        var out = Set<String>()
        if let scope, !scope.isEmpty {
            for part in scope.split(separator: " ") {
                out.insert(String(part))
            }
        }
        if let scp { out.formUnion(scp) }
        return out
    }

    /// Returns the principal derived from claims, using `groupsClaim` to
    /// pick group memberships.
    public func principal(groupsClaim: String) -> Principal {
        let scopes = allScopes
        var groups = Set<String>()
        if let v = extra[groupsClaim], let strs = v.asStringArray { groups.formUnion(strs) }
        if groups.isEmpty, let v = extra["roles"], let strs = v.asStringArray {
            groups.formUnion(strs)
        }
        return Principal(subject: sub.value, scopes: scopes, groups: groups)
    }
}

/// A simple JSON value used for claim deserialization. We don't need the
/// full power of MCP's ``Value``; this type is intentionally tiny.
public enum ClaimValue: Codable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([ClaimValue])
    case object([String: ClaimValue])
    case null

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let v = try? c.decode(Bool.self) {
            self = .bool(v)
        } else if let v = try? c.decode(Int.self) {
            self = .int(v)
        } else if let v = try? c.decode(Double.self) {
            self = .double(v)
        } else if let v = try? c.decode(String.self) {
            self = .string(v)
        } else if let v = try? c.decode([ClaimValue].self) {
            self = .array(v)
        } else if let v = try? c.decode([String: ClaimValue].self) {
            self = .object(v)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// Returns the value as `[String]` if it can be coerced.
    public var asStringArray: [String]? {
        switch self {
        case .array(let arr):
            var out: [String] = []
            for v in arr {
                if case let .string(s) = v { out.append(s) } else { return nil }
            }
            return out
        case .string(let s):
            return [s]
        default:
            return nil
        }
    }
}

/// JSON dynamic coding key used by ``MCPClaims``.
struct DynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?
    init(_ s: String) { self.stringValue = s; self.intValue = nil }
    init?(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
    init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
}

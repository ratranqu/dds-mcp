/// The authenticated principal making a request.
///
/// In OAuth 2.1 mode, ``Principal`` is derived from validated JWT claims.
/// In stdio (development) mode, the server constructs a synthetic
/// ``Principal/local`` with no claims.
public struct Principal: Hashable, Sendable {
    /// The OAuth `sub` claim, or `nil` for the local stdio principal.
    public let subject: String?
    /// The set of OAuth scopes granted to the token (`scope` claim, space-split).
    public let scopes: Set<String>
    /// The set of group/role memberships, drawn from a configurable claim
    /// (defaults to `groups`, with `roles` as a fallback).
    public let groups: Set<String>

    public init(
        subject: String?,
        scopes: Set<String> = [],
        groups: Set<String> = []
    ) {
        self.subject = subject
        self.scopes = scopes
        self.groups = groups
    }

    /// A synthetic principal used by the stdio transport in local-dev mode.
    /// Has no subject, no scopes, no groups — and the ACL therefore must
    /// include an explicit allow rule with `principal: { local: true }`.
    public static let local = Principal(subject: nil, scopes: [], groups: [])
}

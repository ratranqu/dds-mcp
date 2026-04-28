/// A predicate that matches a ``Principal``.
///
/// Multiple matchers in the same rule are AND-combined: all must hold.
/// Empty matchers match nothing. The special ``localDev`` matcher matches
/// the synthetic ``Principal/local`` used by the stdio transport.
public struct PrincipalMatcher: Hashable, Sendable, Codable {
    /// Match by exact `sub` claim.
    public var subject: String?
    /// Match by required scope membership (the principal must have *all* listed scopes).
    public var scopes: Set<String>
    /// Match by required group membership (the principal must be in *any* listed group).
    public var anyGroup: Set<String>
    /// If `true`, this matcher matches the local stdio principal only.
    public var localDev: Bool

    public init(
        subject: String? = nil,
        scopes: Set<String> = [],
        anyGroup: Set<String> = [],
        localDev: Bool = false
    ) {
        self.subject = subject
        self.scopes = scopes
        self.anyGroup = anyGroup
        self.localDev = localDev
    }

    /// Returns `true` if `principal` satisfies this matcher.
    public func matches(_ principal: Principal) -> Bool {
        if localDev { return principal == .local }
        if let subject, principal.subject != subject { return false }
        if !scopes.isEmpty, !scopes.isSubset(of: principal.scopes) { return false }
        if !anyGroup.isEmpty, principal.groups.isDisjoint(with: anyGroup) { return false }
        // An empty matcher (no fields set) does *not* match — guard against
        // accidental config that would grant world-readable access.
        let hasAtLeastOneCondition =
            subject != nil || !scopes.isEmpty || !anyGroup.isEmpty || localDev
        return hasAtLeastOneCondition
    }

    private enum CodingKeys: String, CodingKey {
        case subject, scopes, anyGroup, localDev
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subject = try container.decodeIfPresent(String.self, forKey: .subject)
        self.scopes = try container.decodeIfPresent(Set<String>.self, forKey: .scopes) ?? []
        self.anyGroup = try container.decodeIfPresent(Set<String>.self, forKey: .anyGroup) ?? []
        self.localDev = try container.decodeIfPresent(Bool.self, forKey: .localDev) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(subject, forKey: .subject)
        if !scopes.isEmpty { try container.encode(scopes, forKey: .scopes) }
        if !anyGroup.isEmpty { try container.encode(anyGroup, forKey: .anyGroup) }
        if localDev { try container.encode(localDev, forKey: .localDev) }
    }
}

/// A grant within an ACL rule: which datasources and tools this rule permits.
public struct ACLGrant: Hashable, Sendable, Codable {
    /// The datasource ID this grant applies to.
    public let datasource: DatasourceID
    /// The tools allowed on that datasource. The literal string `"*"`
    /// matches every tool registered for the datasource.
    public let tools: Set<String>

    public init(datasource: DatasourceID, tools: Set<String>) {
        self.datasource = datasource
        self.tools = tools
    }
}

/// A single ACL rule.
public struct ACLRule: Hashable, Sendable, Codable {
    /// The principal predicate.
    public let principal: PrincipalMatcher
    /// The grants this rule confers when ``principal`` matches.
    public let allow: [ACLGrant]

    public init(principal: PrincipalMatcher, allow: [ACLGrant]) {
        self.principal = principal
        self.allow = allow
    }
}

/// The full Access Control List, as a flat list of rules. Rules are
/// considered in the order they appear; matching is OR-combined across rules.
///
/// The default policy is **deny**: if no rule grants access, access is denied.
public struct ACL: Sendable {
    /// All configured rules, in source order.
    public let rules: [ACLRule]

    public init(rules: [ACLRule]) {
        self.rules = rules
    }

    /// Returns `true` if ``principal`` is permitted to invoke ``tool`` on ``datasource``.
    ///
    /// - Parameters:
    ///   - principal: The authenticated principal making the request.
    ///   - datasource: The datasource the call targets.
    ///   - tool: The tool name being invoked.
    public func isAllowed(
        principal: Principal,
        datasource: DatasourceID,
        tool: String
    ) -> Bool {
        for rule in rules where rule.principal.matches(principal) {
            for grant in rule.allow where grant.datasource == datasource {
                if grant.tools.contains("*") { return true }
                if grant.tools.contains(tool) { return true }
            }
        }
        return false
    }

    /// Returns the list of (datasource, tool) pairs visible to ``principal``,
    /// drawn from the supplied registry. Used by the `tools/list` handler to
    /// pre-filter results.
    public func visibleTools(
        for principal: Principal,
        among registered: [(datasource: DatasourceID, tool: String)]
    ) -> [(datasource: DatasourceID, tool: String)] {
        registered.filter { isAllowed(principal: principal, datasource: $0.datasource, tool: $0.tool) }
    }
}

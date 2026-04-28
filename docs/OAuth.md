# OAuth 2.1 setup

`dds-mcp` is **only** an OAuth resource server — it never issues
tokens. Operators bring their own identity provider (IdP). The server:

1. Parses the `Authorization: Bearer <jwt>` header on every `/mcp`
   request.
2. Verifies the JWT against the configured issuer's JWKS (cached and
   refreshed on a TTL).
3. Verifies `iss`, `aud`, `exp`, and `nbf` (when present).
4. Verifies that all `oauth.requiredScopes` are carried by the token.
5. Builds a `Principal` from `sub`, scopes (`scope` and/or `scp`), and
   the configured `oauth.groupsClaim` (with `roles` as a fallback).

Failed auth replies `401` with a
`WWW-Authenticate: Bearer resource_metadata="<url>"` header so MCP
clients can auto-discover the protected-resource metadata at
`GET /.well-known/oauth-protected-resource`.

## Minimum config

```yaml
oauth:
  enabled: true
  issuerURL: https://idp.example.com/realms/dds
  audience: dds-mcp
  jwksRefreshSeconds: 3600
  requiredScopes: [mcp.use]
  groupsClaim: groups
```

## Provider examples

### Keycloak

Realm: `dds`. Client `dds-mcp` configured as a "bearer-only" client
with audience mapping enabled.

```yaml
oauth:
  enabled: true
  issuerURL: https://keycloak.example.com/realms/dds
  audience: dds-mcp
  groupsClaim: groups
```

Make sure your client's "Audience" mapper adds `dds-mcp` to the `aud`
claim. Keycloak's default token includes `groups` as part of the OIDC
profile when the corresponding mapper is enabled.

### Auth0

```yaml
oauth:
  enabled: true
  issuerURL: https://YOUR_TENANT.auth0.com/
  audience: https://api.dds-mcp.example.com
  groupsClaim: https://dds-mcp.example.com/groups
```

Auth0 issuer URLs include a trailing slash — make sure your token's
`iss` claim matches exactly. Group claims must be added via a
Post-Login Action and are typically namespaced (`https://...`).

### Okta

```yaml
oauth:
  enabled: true
  issuerURL: https://YOUR_ORG.okta.com/oauth2/default
  audience: api://dds-mcp
  groupsClaim: groups
```

Define a custom authorization server, add the `api://dds-mcp` audience,
and a `groups` claim in token claims.

### Microsoft Entra ID (Azure AD)

```yaml
oauth:
  enabled: true
  issuerURL: https://login.microsoftonline.com/<tenant>/v2.0
  audience: api://dds-mcp
  groupsClaim: groups
```

Entra emits scopes as `scp` (an array). The validator handles both
`scope` (space-separated) and `scp` (array) automatically.

## Troubleshooting

- **Every request is 401.** Use `--log-level debug` to see the
  validator's reason. Most common: `iss` mismatch, missing `aud`, or
  the JWKS endpoint isn't reachable from the server pod (NetworkPolicy
  or no egress to the IdP).
- **403 with `error="insufficient_scope"`.** Token lacks one of
  `oauth.requiredScopes`.
- **JWKS keeps refetching.** `jwksRefreshSeconds` is too low for your
  IdP's caching headers — set to `3600` or higher.
- **Local development without OAuth.** Set `transport: stdio`, then
  the server runs with the synthetic `Principal.local`. Add a matching
  ACL rule with `principal: { localDev: true }` to grant access.

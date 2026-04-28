# Access Control List (ACL)

The ACL maps authenticated principals to per-datasource, per-tool
grants. The default policy is **deny** — unmatched requests are
rejected.

## Vocabulary

A **principal** is what the server derives from a validated bearer
token (`Principal { subject, scopes, groups }`) or, in stdio mode, the
synthetic `Principal.local`.

A **rule** has two parts:

```yaml
- principal:
    # any combination of: subject, scopes, anyGroup, localDev
    anyGroup: [traders]
  allow:
    - datasource: trades
      tools: [postgres.query, postgres.list_tables]
```

- All matchers within a rule are AND-combined: every present matcher
  must hold for the rule to apply.
- Rules across the list are OR-combined: any matching rule that grants
  the tool yields access.
- Empty matchers (no matcher fields set) deliberately match nothing,
  to prevent accidental world-readable rules.

## Tool naming

Tools registered by the Postgres backend are namespaced as
`{datasource_id}.tool`:

- `{id}.list_schemas`
- `{id}.list_tables`
- `{id}.describe_table`
- `{id}.query`
- `{id}.refresh_schema`
- `{id}.execute` (only when `mode: read-write`)
- `{id}.saved.<name>` for each saved query

`tools: ["*"]` is the wildcard granting every tool registered for that
datasource.

## Matcher reference

| Field | Behaviour |
|---|---|
| `subject` | Match if `sub` claim equals this string. |
| `scopes` | Match if the principal has **all** listed scopes (subset). |
| `anyGroup` | Match if the principal is in **any** listed group (intersection non-empty). |
| `localDev` | Match the synthetic local principal used by the stdio transport. |

## Examples

### Read-only access to one datasource for a group

```yaml
acl:
  - principal:
      anyGroup: [traders]
    allow:
      - datasource: trades
        tools: [postgres.query, postgres.list_tables, postgres.describe_table, postgres.list_schemas]
```

### Admin access via a scope

```yaml
acl:
  - principal:
      scopes: [mcp.admin]
    allow:
      - datasource: trades
        tools: ["*"]
      - datasource: ops
        tools: ["*"]
```

### Per-user grant

```yaml
acl:
  - principal:
      subject: alice@example.com
    allow:
      - datasource: trades
        tools: [postgres.query]
```

### Local-dev unrestricted access (stdio only)

```yaml
acl:
  - principal: { localDev: true }
    allow:
      - datasource: trades
        tools: ["*"]
```

## Debugging

Run with `--log-level debug`. Denied requests log the principal
(redacting nothing client-side, so set `redact` in your shipping
pipeline if your subjects are PII) and the matched rule (or the lack
thereof).

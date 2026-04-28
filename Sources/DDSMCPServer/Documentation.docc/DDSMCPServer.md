# ``DDSMCPServer``

MCP server wiring: registry-to-handler dispatch, OAuth resource-server,
and the stdio + Streamable-HTTP transport adapters.

## Overview

The MCP wire protocol is provided by
[modelcontextprotocol/swift-sdk](https://github.com/modelcontextprotocol/swift-sdk).
This module attaches our authorization, telemetry, and registry
machinery to it:

- ``MCPServerSetup`` — registers handlers for `tools/list`,
  `tools/call`, `resources/list`, `resources/templates/list`, and
  `resources/read` against ``DDSMCPCore/ToolRegistry`` and
  ``DDSMCPCore/ResourceRegistry``. Translates ``DDSMCPCore/DDSMCPError``
  into the SDK's `MCPError` so JSON-RPC responses carry sensible codes
  and messages.
- ``OAuthValidator`` — JWT validation against an external IdP's JWKS
  (cached + TTL-refreshed by ``JWKSCache``). Verifies `iss`, `aud`,
  `exp`, `nbf`, and required scopes; derives a ``DDSMCPCore/Principal``
  from claims.
- ``HTTPMCPService`` — Hummingbird-backed Streamable HTTP transport,
  exposing `/mcp`, `/.well-known/oauth-protected-resource`, `/healthz`,
  `/readyz`. Per-request, the validated principal is bound to
  ``PrincipalContext/current`` so tool handlers can read it back.
- ``StdioMCPService`` — local-development stdio transport; binds the
  synthetic ``DDSMCPCore/Principal/local``.

## Topics

### Wiring

- ``MCPServerSetup``

### OAuth

- ``OAuthValidator``
- ``OAuthProtectedResourceMetadata``
- ``MCPClaims``
- ``ClaimValue``
- ``JWKSCache``

### Transports

- ``HTTPMCPService``
- ``StdioMCPService``
- ``PrincipalContext``

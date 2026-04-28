# ``DDSMCPConfig``

YAML configuration for the dds-mcp server, with secret resolution and
post-load validation.

## Overview

The pipeline:

1. Read the YAML file.
2. Walk the parsed tree and resolve every string leaf via
   ``SecretResolver`` (so `${env:...}` and `${file:...}` are expanded
   before Codable sees them).
3. Decode into ``DDSMCPConfig``.
4. Run ``ConfigValidator`` for cross-field checks (referential
   integrity, range checks, transport/auth invariants).

See `docs/Configuration.md` for the field-by-field reference.

## Topics

### Top-level

- ``DDSMCPConfig``

### Subsections

- ``ServerConfig``
- ``OAuthConfig``
- ``TelemetryConfig``
- ``DatasourceConfig``
- ``SavedQueryConfig``

### Loading

- ``ConfigLoader``
- ``SecretResolver``
- ``ConfigValidator``

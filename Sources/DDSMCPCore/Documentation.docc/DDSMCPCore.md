# ``DDSMCPCore``

Cross-cutting types used by every other dds-mcp module: the
``Datasource`` protocol, the ACL, the principal model, and tracing /
metrics helpers.

## Overview

`DDSMCPCore` carries no domain knowledge of any specific datasource
backend. It defines:

- ``DatasourceID``, ``DatasourceMode``, ``DatasourceKind``,
  ``DatasourceDescriptor`` — the static identity of a datasource.
- ``Datasource`` — the protocol every backend conforms to.
- ``Principal``, ``PrincipalMatcher``, ``ACLGrant``, ``ACLRule``,
  ``ACL`` — the authorization model.
- ``ToolRegistry`` and ``ResourceRegistry`` — actor-backed,
  ACL-gated registries that the MCP server actor dispatches against.
- ``DDSRequestContext`` — per-request principal / transport propagated
  through `swift-distributed-tracing`'s `ServiceContext`.
- ``DDSMCPError`` and ``CallOutcome`` — the canonical error taxonomy
  and outcome label used in metrics & spans.
- ``TelemetryNames`` and ``withTelemetrySpan(_:kind:attributes:durationMetric:outcomeCounter:operation:)`` —
  stable attribute / metric names plus a wrapper that emits a span and
  records duration / outcome with consistent dimensions.

## Topics

### Datasources

- ``Datasource``
- ``DatasourceID``
- ``DatasourceKind``
- ``DatasourceMode``
- ``DatasourceDescriptor``

### Authorization

- ``Principal``
- ``PrincipalMatcher``
- ``ACLGrant``
- ``ACLRule``
- ``ACL``

### Registries

- ``ToolRegistry``
- ``RegisteredTool``
- ``ToolHandler``
- ``ResourceRegistry``
- ``RegisteredResource``
- ``ResourceHandler``
- ``ResourceURIMatcher``

### Errors and telemetry

- ``DDSMCPError``
- ``CallOutcome``
- ``DDSRequestContext``
- ``TelemetryNames``
- ``withTelemetrySpan(_:kind:attributes:durationMetric:outcomeCounter:operation:)``
- ``incrementCounter(_:by:dimensions:)``
- ``recordDuration(_:seconds:dimensions:)``
- ``durationInSeconds(_:)``

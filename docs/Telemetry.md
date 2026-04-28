# Telemetry

`dds-mcp` emits all three OpenTelemetry signals — traces, metrics, and
logs — via [swift-otel](https://github.com/swift-otel/swift-otel) and
exports them over OTLP.

## Configuration

```yaml
telemetry:
  serviceName: dds-mcp
  otlp:
    endpoint: ${env:OTEL_EXPORTER_OTLP_ENDPOINT}
    wire: grpc
  sampling:
    strategy: parentbased-traceidratio
    ratio: 1.0
```

All three signals share the same OTLP exporter configuration. swift-otel
also honours the standard env vars (`OTEL_SERVICE_NAME`,
`OTEL_TRACES_EXPORTER=none`, etc.) — those override the YAML.

## Stable attributes & metric names

Defined in `TelemetryNames` and used everywhere telemetry is emitted:

| Attribute | Meaning |
|---|---|
| `dds_mcp.datasource.id` | Configured datasource id. |
| `dds_mcp.datasource.kind` | Backend kind (`postgres`). |
| `dds_mcp.datasource.mode` | `read-only` or `read-write`. |
| `dds_mcp.tool.name` | MCP tool name. |
| `dds_mcp.resource.uri` | MCP resource URI. |
| `dds_mcp.principal.subject` | OAuth `sub`. |
| `dds_mcp.transport` | `http` or `stdio`. |
| `dds_mcp.outcome` | `ok`, `unauthorized`, `forbidden`, `validation`, `not_found`, `timeout`, `limit_exceeded`, `upstream`, `error`. |
| `dds_mcp.result.row_count` | Result row count for tools that produce rows. |
| `dds_mcp.result.bytes` | Approximate JSON byte size for tools that produce data. |

| Metric | Type | Notes |
|---|---|---|
| `dds_mcp.tool.duration.seconds` | histogram | Per-tool latency, dimensioned by tool/datasource/outcome. |
| `dds_mcp.tool.calls` | counter | Tool calls keyed by outcome. |
| `dds_mcp.resource.reads` | counter | Resource reads keyed by outcome. |
| `dds_mcp.postgres.query.duration.seconds` | histogram | Upstream Postgres query latency. |
| `dds_mcp.postgres.queries` | counter | Postgres query outcomes. |

## Sampling

The default `parentbased-traceidratio` honours upstream sampling
decisions and falls back to a TraceID ratio. Set `ratio: 1.0` to
sample everything (recommended in dev / low-traffic prod);
`ratio: 0.05` for a 5% sample at higher volumes.

## Useful queries

In whichever backend you're using:

- **Per-tool p50/p95/p99 latency:**

  ```promql
  histogram_quantile(0.95,
    sum by (le, dds_mcp_tool_name) (
      rate(dds_mcp_tool_duration_seconds_bucket[5m])))
  ```

- **Outcomes breakdown:**

  ```promql
  sum by (dds_mcp_outcome) (rate(dds_mcp_tool_calls[5m]))
  ```

- **Trace search:** filter by `dds_mcp.tool.name="trades.query"` to
  find a specific tool's spans, or by
  `dds_mcp.principal.subject="alice@..."` for a specific user.

## Logs

`swift-log` is bridged to the OTel logs exporter. Standard structured
metadata is preserved, plus the per-request fields populated by
`Principal` / `DDSRequestContext`.

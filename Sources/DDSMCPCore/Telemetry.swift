import Logging
import Metrics
import Tracing

/// Stable namespace for DDS-MCP telemetry attribute and metric names.
///
/// All emitted span attributes and metric labels use these constants so
/// dashboards and alerting can rely on stable identifiers.
public enum TelemetryNames {
    /// Span attribute namespace prefix.
    public static let attrPrefix = "dds_mcp"

    /// Tool span attribute keys.
    public enum Attr {
        public static let datasource = "dds_mcp.datasource.id"
        public static let datasourceKind = "dds_mcp.datasource.kind"
        public static let datasourceMode = "dds_mcp.datasource.mode"
        public static let tool = "dds_mcp.tool.name"
        public static let resourceURI = "dds_mcp.resource.uri"
        public static let principalSubject = "dds_mcp.principal.subject"
        public static let transport = "dds_mcp.transport"
        public static let outcome = "dds_mcp.outcome"
        public static let rowCount = "dds_mcp.result.row_count"
        public static let resultBytes = "dds_mcp.result.bytes"
    }

    /// Metric names.
    public enum Metric {
        /// Histogram of tool-call durations, in seconds.
        public static let toolDurationSeconds = "dds_mcp.tool.duration.seconds"
        /// Counter of tool calls keyed by outcome.
        public static let toolCalls = "dds_mcp.tool.calls"
        /// Counter of resource reads keyed by outcome.
        public static let resourceReads = "dds_mcp.resource.reads"
        /// Histogram of upstream Postgres query durations, in seconds.
        public static let postgresQueryDurationSeconds = "dds_mcp.postgres.query.duration.seconds"
        /// Counter of upstream Postgres query outcomes.
        public static let postgresQueries = "dds_mcp.postgres.queries"
    }
}

/// Outcome label used in metrics and span attributes.
public enum CallOutcome: String, Hashable, Sendable {
    case ok
    case unauthorized
    case forbidden
    case validation
    case notFound = "not_found"
    case timeout
    case limitExceeded = "limit_exceeded"
    case upstream
    case error
}

extension CallOutcome {
    /// The outcome derived from a thrown error.
    public init(error: any Error) {
        switch error as? DDSMCPError {
        case .unauthorized: self = .unauthorized
        case .forbidden: self = .forbidden
        case .notFound: self = .notFound
        case .validation: self = .validation
        case .timeout: self = .timeout
        case .limitExceeded: self = .limitExceeded
        case .upstream: self = .upstream
        case .internal, .none: self = .error
        }
    }
}

/// Increments a counter. Errors in the metric backend are swallowed —
/// telemetry must never break the request path.
public func incrementCounter(
    _ name: String,
    by amount: Int64 = 1,
    dimensions: [(String, String)] = []
) {
    Counter(label: name, dimensions: dimensions).increment(by: amount)
}

/// Records a duration in seconds. Errors are swallowed.
public func recordDuration(
    _ name: String,
    seconds: Double,
    dimensions: [(String, String)] = []
) {
    Timer(label: name, dimensions: dimensions, preferredDisplayUnit: .seconds)
        .recordSeconds(seconds)
}

/// Converts a `Duration` to fractional seconds.
public func durationInSeconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds)
        + Double(duration.components.attoseconds) / 1_000_000_000_000_000_000.0
}

/// Wraps a unit of work in a tracing span, populates standard attributes,
/// and records duration + outcome metrics.
///
/// The closure receives the started span so it can attach extra attributes
/// (e.g. row count) before returning.
///
/// - Parameters:
///   - operationName: Span name, e.g. `"tool.call:postgres.query"`.
///   - kind: Span kind. Defaults to `.internal`.
///   - attributes: Initial attribute name/value pairs that are also used as
///     metric dimensions for any recorded duration / counter.
///   - durationMetric: Optional metric label to record duration into.
///   - outcomeCounter: Optional metric label to increment with the outcome.
///   - operation: The work to perform.
@available(macOS 10.15, *)
public func withTelemetrySpan<T: Sendable>(
    _ operationName: String,
    kind: SpanKind = .internal,
    attributes: [(String, String)] = [],
    durationMetric: String? = nil,
    outcomeCounter: String? = nil,
    operation: @Sendable (any Span) async throws -> T
) async throws -> T {
    let start = ContinuousClock.now
    do {
        return try await withSpan(operationName, ofKind: kind) { span in
            for (key, value) in attributes {
                span.attributes[key] = value
            }
            do {
                let result = try await operation(span)
                let elapsed = durationInSeconds(ContinuousClock.now - start)
                let dims = attributes + [(TelemetryNames.Attr.outcome, CallOutcome.ok.rawValue)]
                if let durationMetric { recordDuration(durationMetric, seconds: elapsed, dimensions: dims) }
                if let outcomeCounter { incrementCounter(outcomeCounter, dimensions: dims) }
                span.attributes[TelemetryNames.Attr.outcome] = CallOutcome.ok.rawValue
                return result
            } catch {
                let elapsed = durationInSeconds(ContinuousClock.now - start)
                let outcome = CallOutcome(error: error)
                let dims = attributes + [(TelemetryNames.Attr.outcome, outcome.rawValue)]
                if let durationMetric { recordDuration(durationMetric, seconds: elapsed, dimensions: dims) }
                if let outcomeCounter { incrementCounter(outcomeCounter, dimensions: dims) }
                span.attributes[TelemetryNames.Attr.outcome] = outcome.rawValue
                span.recordError(error)
                span.setStatus(SpanStatus(code: .error, message: "\(error)"))
                throw error
            }
        }
    } catch {
        throw error
    }
}

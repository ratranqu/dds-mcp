import Foundation
import MCP
import PostgresNIO

import DDSMCPCore

/// Encodes Postgres query results as MCP ``Value``s for inclusion in
/// ``CallTool/Result/structuredContent``.
///
/// We emit a stable JSON shape:
///
/// ```json
/// {
///   "columns":  [{"name": "...", "type": "..."}],
///   "rows":     [[v0, v1, ...], ...],
///   "rowCount": 7,
///   "truncated": false
/// }
/// ```
///
/// Cells are decoded via ``PostgresCell/decode(_:)`` for the well-known
/// integer / floating-point / boolean / text types. Other types fall back
/// to their Postgres text representation, which is JSON-compatible.
public enum ResultEncoder {
    /// Per-call result limits.
    public struct Limits: Sendable {
        public var maxRows: Int
        public var maxResultBytes: Int

        public init(maxRows: Int, maxResultBytes: Int) {
            self.maxRows = maxRows
            self.maxResultBytes = maxResultBytes
        }
    }

    /// The encoded result, plus diagnostics.
    public struct Encoded: Sendable {
        public let value: Value
        public let rowCount: Int
        public let truncated: Bool
        public let approximateBytes: Int
    }

    /// Drains `stream` into an MCP ``Value`` respecting `limits`.
    public static func encode(stream: PostgresRowSequence, limits: Limits) async throws -> Encoded {
        var rows: [Value] = []
        var truncated = false
        var approximateBytes = 0
        var capturedColumns: [Value]? = nil
        var rowCount = 0

        for try await row in stream {
            rowCount += 1
            if rows.count >= limits.maxRows || approximateBytes >= limits.maxResultBytes {
                truncated = true
                continue
            }
            if capturedColumns == nil {
                capturedColumns = row.map { cell in
                    Value.object([
                        "name": .string(cell.columnName),
                        "type": .string("\(cell.dataType)"),
                    ])
                }
            }
            let cells = row.map(Self.cellToValue)
            for v in cells {
                approximateBytes += approximateSize(v)
            }
            rows.append(.array(cells))
        }

        let object: Value = .object([
            "columns": .array(capturedColumns ?? []),
            "rows": .array(rows),
            "rowCount": .int(rowCount),
            "truncated": .bool(truncated),
        ])
        return Encoded(
            value: object,
            rowCount: rowCount,
            truncated: truncated,
            approximateBytes: approximateBytes)
    }

    /// Best-effort cell → MCP ``Value`` conversion.
    static func cellToValue(_ cell: PostgresCell) -> Value {
        guard cell.bytes != nil else { return .null }
        switch cell.dataType {
        case .bool:
            if let v = try? cell.decode(Bool.self) { return .bool(v) }
        case .int2:
            if let v = try? cell.decode(Int16.self) { return .int(Int(v)) }
        case .int4:
            if let v = try? cell.decode(Int32.self) { return .int(Int(v)) }
        case .int8:
            if let v = try? cell.decode(Int64.self) { return .int(Int(v)) }
        case .float4:
            if let v = try? cell.decode(Float.self) { return .double(Double(v)) }
        case .float8:
            if let v = try? cell.decode(Double.self) { return .double(v) }
        case .text, .varchar, .name, .bpchar, .char:
            if let v = try? cell.decode(String.self) { return .string(v) }
        default:
            break
        }
        // Fallback: decode as String. PostgresNIO's String decoder accepts
        // any text-format value and most binary-format scalars.
        if let v = try? cell.decode(String.self) { return .string(v) }
        return .null
    }

    /// Cheap approximation of a value's serialized JSON byte size, used for
    /// the result-size cap (we'd rather over-count than miss the limit).
    static func approximateSize(_ value: Value) -> Int {
        switch value {
        case .null: return 4
        case .bool: return 5
        case .int(let i): return String(i).count
        case .double(let d): return String(d).count
        case .string(let s): return s.utf8.count + 2
        case .data: return 8
        case .array(let a): return a.reduce(2) { $0 + approximateSize($1) + 1 }
        case .object(let o):
            return o.reduce(2) { acc, kv in
                acc + kv.key.utf8.count + 3 + approximateSize(kv.value) + 1
            }
        }
    }
}

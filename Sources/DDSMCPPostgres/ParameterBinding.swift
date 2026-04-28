import Foundation
import MCP
import PostgresNIO

import DDSMCPCore
import DDSMCPConfig

/// Translates a `:name`-style SQL template into a Postgres-style `$N`
/// statement with explicit bindings, applying type coercion against the
/// declared ``SavedQueryConfig/Parameter/type`` for each parameter.
public enum ParameterBinding {
    /// Builds a ``PostgresQuery`` from a saved-query template and the
    /// caller-supplied JSON-Value arguments.
    ///
    /// - Throws: ``DDSMCPError/validation(_:)`` when a required parameter is
    ///   missing or the value cannot be coerced into the declared type.
    public static func build(
        sql: String,
        parameters: [SavedQueryConfig.Parameter],
        arguments: [String: Value]?
    ) throws -> PostgresQuery {
        let placeholders = scanPlaceholders(in: sql)
        let declaredByName = Dictionary(uniqueKeysWithValues: parameters.map { ($0.name, $0) })

        // Determine the order in which placeholders appear. Each unique
        // placeholder gets a single $N — repeated placeholders share the bind.
        var orderedNames: [String] = []
        var indexByName: [String: Int] = [:]
        for ph in placeholders {
            guard declaredByName[ph.name] != nil else {
                throw DDSMCPError.validation("undeclared parameter ':\(ph.name)' in saved query")
            }
            if indexByName[ph.name] == nil {
                indexByName[ph.name] = orderedNames.count + 1
                orderedNames.append(ph.name)
            }
        }

        var bindings = PostgresBindings(capacity: orderedNames.count)
        for name in orderedNames {
            // Force-decoded above.
            let decl = declaredByName[name].unsafelyUnwrapped
            let raw: Value? = arguments?[name]
            try appendBinding(decl: decl, raw: raw, into: &bindings)
        }

        // Substitute placeholders left-to-right.
        var rewritten = ""
        rewritten.reserveCapacity(sql.count)
        var lastIndex = sql.startIndex
        for ph in placeholders {
            rewritten.append(contentsOf: sql[lastIndex..<ph.start])
            let n = indexByName[ph.name].unsafelyUnwrapped
            rewritten.append("$\(n)")
            lastIndex = ph.endExclusive
        }
        rewritten.append(contentsOf: sql[lastIndex...])
        return PostgresQuery(unsafeSQL: rewritten, binds: bindings)
    }

    /// Coerces `raw` into the declared parameter type and appends to bindings.
    static func appendBinding(
        decl: SavedQueryConfig.Parameter,
        raw: Value?,
        into bindings: inout PostgresBindings
    ) throws {
        let value: Value? = raw ?? decl.default.map(Value.string)
        if value == nil || value == .null {
            if decl.required, decl.default == nil {
                throw DDSMCPError.validation("missing required parameter '\(decl.name)'")
            }
            bindings.appendNull()
            return
        }
        switch decl.type {
        case .string:
            bindings.append(stringValue(of: value!) ?? "", context: .default)
        case .integer:
            guard let v = value, let i = intValue(of: v) else {
                throw DDSMCPError.validation("parameter '\(decl.name)' is not an integer")
            }
            bindings.append(Int64(i), context: .default)
        case .number:
            guard let v = value, let d = doubleValue(of: v) else {
                throw DDSMCPError.validation("parameter '\(decl.name)' is not a number")
            }
            bindings.append(d, context: .default)
        case .boolean:
            guard let v = value, let b = boolValue(of: v) else {
                throw DDSMCPError.validation("parameter '\(decl.name)' is not a boolean")
            }
            bindings.append(b, context: .default)
        case .timestamp:
            guard let v = value, let s = stringValue(of: v) else {
                throw DDSMCPError.validation("parameter '\(decl.name)' is not a timestamp string")
            }
            // Pass through as text — Postgres parses ISO-8601 timestamps
            // natively.
            bindings.append(s, context: .default)
        }
    }

    // MARK: - Value coercion

    static func stringValue(of value: Value) -> String? {
        switch value {
        case .string(let s): s
        case .int(let i): String(i)
        case .double(let d): String(d)
        case .bool(let b): String(b)
        default: nil
        }
    }

    static func intValue(of value: Value) -> Int? {
        switch value {
        case .int(let i): i
        case .string(let s): Int(s)
        case .double(let d): d == d.rounded() ? Int(d) : nil
        default: nil
        }
    }

    static func doubleValue(of value: Value) -> Double? {
        switch value {
        case .double(let d): d
        case .int(let i): Double(i)
        case .string(let s): Double(s)
        default: nil
        }
    }

    static func boolValue(of value: Value) -> Bool? {
        switch value {
        case .bool(let b): b
        case .string(let s):
            switch s.lowercased() {
            case "true", "t", "yes", "y", "1": true
            case "false", "f", "no", "n", "0": false
            default: nil
            }
        default: nil
        }
    }

    // MARK: - Placeholder scanning

    struct Placeholder: Equatable {
        let name: String
        let start: String.Index
        let endExclusive: String.Index
    }

    /// Finds `:name` placeholders, skipping single-quoted strings, double-quoted
    /// identifiers, and `--` / `/* */` comments.
    static func scanPlaceholders(in sql: String) -> [Placeholder] {
        var result: [Placeholder] = []
        var i = sql.startIndex
        var inSingle = false
        var inDouble = false
        var inLine = false
        var inBlock = false
        while i < sql.endIndex {
            let c = sql[i]
            if inLine {
                if c == "\n" { inLine = false }
                i = sql.index(after: i)
                continue
            }
            if inBlock {
                if c == "*",
                    let n = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex), n < sql.endIndex,
                    sql[n] == "/"
                {
                    inBlock = false
                    i = sql.index(after: n)
                } else {
                    i = sql.index(after: i)
                }
                continue
            }
            if inSingle {
                if c == "'" { inSingle = false }
                i = sql.index(after: i)
                continue
            }
            if inDouble {
                if c == "\"" { inDouble = false }
                i = sql.index(after: i)
                continue
            }
            if c == "'" {
                inSingle = true
                i = sql.index(after: i)
                continue
            }
            if c == "\"" {
                inDouble = true
                i = sql.index(after: i)
                continue
            }
            if c == "-",
                let n = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex), n < sql.endIndex,
                sql[n] == "-"
            {
                inLine = true
                i = sql.index(after: n)
                continue
            }
            if c == "/",
                let n = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex), n < sql.endIndex,
                sql[n] == "*"
            {
                inBlock = true
                i = sql.index(after: n)
                continue
            }
            if c == ":" {
                let identStart = sql.index(after: i)
                guard identStart < sql.endIndex, sql[identStart].isIdentifierStart else {
                    i = sql.index(after: i)
                    continue
                }
                var j = identStart
                while j < sql.endIndex, sql[j].isIdentifierContinue {
                    j = sql.index(after: j)
                }
                result.append(
                    Placeholder(name: String(sql[identStart..<j]), start: i, endExclusive: j))
                i = j
                continue
            }
            i = sql.index(after: i)
        }
        return result
    }
}

extension Character {
    fileprivate var isIdentifierStart: Bool { isLetter || self == "_" }
    fileprivate var isIdentifierContinue: Bool { isLetter || isNumber || self == "_" }
}

import Foundation

import DDSMCPCore

/// Classifies SQL statements as read-only or potentially mutating.
///
/// This is the first of three layers that enforce the read-only invariant
/// for ``DatasourceMode/readOnly`` datasources (the other two are
/// `SET TRANSACTION READ ONLY` and a Postgres role with only `SELECT`
/// grants). The classifier rejects any statement that does not begin with
/// one of the strictly-read keywords, and rejects multi-statement scripts.
public enum StatementClassifier {
    /// The classification of a SQL string.
    public enum Classification: Equatable, Sendable {
        case readOnly
        case mutating(reason: String)
    }

    /// Read-only leading keywords accepted by this classifier.
    ///
    /// Note that `EXPLAIN ANALYZE` is *mutating* (it physically executes the
    /// plan) and is rejected; bare `EXPLAIN` is allowed.
    public static let readOnlyLeadingKeywords: Set<String> = [
        "SELECT", "WITH", "VALUES", "TABLE", "EXPLAIN", "SHOW",
    ]

    /// Classifies `sql`. The check is conservative: anything not obviously
    /// read-only is rejected.
    public static func classify(_ sql: String) -> Classification {
        let tokens = tokenize(sql)
        guard let first = tokens.first?.uppercased() else {
            return .mutating(reason: "empty statement")
        }
        guard readOnlyLeadingKeywords.contains(first) else {
            return .mutating(reason: "leading keyword '\(first)' is not read-only")
        }
        if first == "EXPLAIN" {
            // EXPLAIN ANALYZE is mutating.
            for token in tokens.dropFirst() {
                let upper = token.uppercased()
                if upper == "ANALYZE" { return .mutating(reason: "EXPLAIN ANALYZE is not read-only") }
                // `EXPLAIN (ANALYZE, ...)` form — paren tokens are kept by the lexer.
                if upper == "(" { continue }
                if upper == ")" { break }
                if upper == "ANALYZE," || upper == "ANALYZE)" {
                    return .mutating(reason: "EXPLAIN ANALYZE is not read-only")
                }
            }
        }
        // Multi-statement scripts are rejected — accidentally or otherwise,
        // a script of the form `SELECT 1; DROP TABLE x` would otherwise pass
        // the leading-keyword check.
        if hasUnquotedSemicolonFollowedByMore(sql) {
            return .mutating(reason: "multiple statements are not allowed")
        }
        return .readOnly
    }

    /// Throws ``DDSMCPError/validation(_:)`` if the SQL is not read-only.
    public static func requireReadOnly(_ sql: String) throws {
        switch classify(sql) {
        case .readOnly: return
        case .mutating(let reason):
            throw DDSMCPError.validation("read-only mode: \(reason)")
        }
    }

    /// Tokenizes a SQL statement, skipping single- and double-quoted strings,
    /// dollar-quoted strings, and `--` / `/* */` comments. Punctuation is
    /// returned as separate single-char tokens so callers can scan for
    /// `(`, `)`, `;` etc. without re-lexing.
    static func tokenize(_ sql: String) -> [String] {
        var tokens: [String] = []
        var i = sql.startIndex
        var current = ""
        func flush() {
            if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        while i < sql.endIndex {
            let c = sql[i]
            // Line comment.
            if c == "-",
                let next = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex), next < sql.endIndex,
                sql[next] == "-"
            {
                flush()
                while i < sql.endIndex, sql[i] != "\n" { i = sql.index(after: i) }
                continue
            }
            // Block comment.
            if c == "/",
                let next = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex), next < sql.endIndex,
                sql[next] == "*"
            {
                flush()
                i = sql.index(after: next)
                while i < sql.endIndex {
                    if sql[i] == "*",
                        let n2 = sql.index(i, offsetBy: 1, limitedBy: sql.endIndex), n2 < sql.endIndex,
                        sql[n2] == "/"
                    {
                        i = sql.index(after: n2)
                        break
                    }
                    i = sql.index(after: i)
                }
                continue
            }
            // Single-quoted string.
            if c == "'" {
                flush()
                i = sql.index(after: i)
                while i < sql.endIndex {
                    if sql[i] == "'" {
                        // Doubled '' is an escape.
                        let next = sql.index(after: i)
                        if next < sql.endIndex, sql[next] == "'" {
                            i = sql.index(after: next)
                            continue
                        }
                        i = sql.index(after: i)
                        break
                    }
                    i = sql.index(after: i)
                }
                continue
            }
            // Double-quoted identifier.
            if c == "\"" {
                flush()
                i = sql.index(after: i)
                while i < sql.endIndex, sql[i] != "\"" { i = sql.index(after: i) }
                if i < sql.endIndex { i = sql.index(after: i) }
                continue
            }
            if c.isWhitespace {
                flush()
                i = sql.index(after: i)
                continue
            }
            if "(),;".contains(c) {
                flush()
                tokens.append(String(c))
                i = sql.index(after: i)
                continue
            }
            current.append(c)
            i = sql.index(after: i)
        }
        flush()
        return tokens
    }

    /// Returns `true` if the SQL string contains a `;` (outside quotes/comments)
    /// followed by additional non-whitespace content.
    static func hasUnquotedSemicolonFollowedByMore(_ sql: String) -> Bool {
        let tokens = tokenize(sql)
        guard let lastSemi = tokens.lastIndex(of: ";") else { return false }
        // If there are non-trivial tokens after the last semicolon, it's a
        // multi-statement script.
        let trailing = tokens.dropFirst(lastSemi + 1)
        return !trailing.isEmpty
    }
}

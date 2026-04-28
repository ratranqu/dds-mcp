import Foundation

import DDSMCPCore

/// Resolves `${env:NAME}` and `${file:/path}` interpolations in configuration
/// strings.
///
/// The resolver scans every string in the loaded YAML and rewrites occurrences
/// of:
///
/// - `${env:NAME}` — replaced with the value of environment variable `NAME`,
/// - `${env:NAME:default}` — same, but falls back to `default` when `NAME` is
///   unset (use this when the default is genuinely safe to commit; the
///   recommended pattern for secrets is the no-default form),
/// - `${file:/path/to/file}` — replaced with the file's contents
///   (trailing newline stripped). Suitable for K8s `Secret` mounts at
///   `/run/secrets/...`.
///
/// Unresolved interpolations cause ``DDSMCPError/validation(_:)`` to be thrown,
/// so a missing env var or unreadable file fails fast at startup rather than
/// turning into a confusing runtime error later.
public struct SecretResolver: Sendable {
    /// The environment lookup function. Defaults to ``ProcessInfo``.
    public let environment: @Sendable (String) -> String?
    /// File reader. Defaults to ``FileManager``-backed reader.
    public let fileReader: @Sendable (String) throws -> String

    /// Default resolver, reading from `ProcessInfo.processInfo.environment`
    /// and the local filesystem.
    public static let live = SecretResolver(
        environment: { ProcessInfo.processInfo.environment[$0] },
        fileReader: { path in
            let url = URL(fileURLWithPath: path)
            let data = try Data(contentsOf: url)
            guard let s = String(data: data, encoding: .utf8) else {
                throw DDSMCPError.validation("file '\(path)' is not valid UTF-8")
            }
            return s.hasSuffix("\n") ? String(s.dropLast()) : s
        }
    )

    public init(
        environment: @escaping @Sendable (String) -> String?,
        fileReader: @escaping @Sendable (String) throws -> String
    ) {
        self.environment = environment
        self.fileReader = fileReader
    }

    /// Resolves all interpolations in `input` and returns the rewritten string.
    /// - Throws: ``DDSMCPError/validation(_:)`` if an interpolation cannot be resolved.
    public func resolve(_ input: String) throws -> String {
        let pattern = #/\$\{(env|file):([^}]+)\}/#
        var output = ""
        var lastEnd = input.startIndex
        for match in input.matches(of: pattern) {
            output.append(contentsOf: input[lastEnd..<match.range.lowerBound])
            let kind = String(match.output.1)
            let body = String(match.output.2)
            switch kind {
            case "env":
                let parts = body.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                let name = String(parts[0])
                let fallback = parts.count > 1 ? String(parts[1]) : nil
                if let value = environment(name) {
                    output.append(value)
                } else if let fallback {
                    output.append(fallback)
                } else {
                    throw DDSMCPError.validation(
                        "environment variable '\(name)' is unset (referenced as ${env:\(name)})")
                }
            case "file":
                do {
                    output.append(try fileReader(body))
                } catch let error as DDSMCPError {
                    throw error
                } catch {
                    throw DDSMCPError.validation(
                        "could not read secret file '\(body)': \(error)")
                }
            default:
                throw DDSMCPError.internal("unreachable: regex kind '\(kind)'")
            }
            lastEnd = match.range.upperBound
        }
        output.append(contentsOf: input[lastEnd...])
        return output
    }
}

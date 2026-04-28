import Foundation

import DDSMCPCore

/// Spawns a Postgres container for the duration of a test, similar in
/// spirit to Testcontainers in other ecosystems.
///
/// Requires `docker` (or `podman`, transparently aliased to `docker`) on
/// `PATH` and the `DDS_MCP_INTEGRATION` environment variable set to a
/// truthy value. When either is missing the integration suite is skipped,
/// so plain unit-only CI runs aren't slowed down.
public final class PostgresContainer: @unchecked Sendable {
    public let host: String
    public let port: Int
    public let username: String
    public let password: String
    public let database: String

    private let containerID: String
    private let runtime: String

    public var url: String {
        "postgres://\(username):\(password)@\(host):\(port)/\(database)"
    }

    /// Returns a running container, or `nil` when integration tests are
    /// not enabled / no container engine is available.
    public static func startIfEnabled(
        image: String = "postgres:16-alpine",
        username: String = "dds",
        password: String = "dds",
        database: String = "dds_test"
    ) async throws -> PostgresContainer? {
        guard
            let flag = ProcessInfo.processInfo.environment["DDS_MCP_INTEGRATION"],
            ["1", "true", "TRUE", "yes"].contains(flag)
        else {
            return nil
        }
        guard let runtime = await detectRuntime() else { return nil }

        // Allocate a free TCP port for host port mapping.
        let port = try freePort()

        // Pull (no-op if already present) and run.
        _ = try await runCommand(runtime, ["pull", image], capture: false)
        let runArgs = [
            "run", "-d",
            "-e", "POSTGRES_USER=\(username)",
            "-e", "POSTGRES_PASSWORD=\(password)",
            "-e", "POSTGRES_DB=\(database)",
            "-p", "\(port):5432",
            image,
        ]
        let id = try await runCommand(runtime, runArgs, capture: true).trimmingCharacters(in: .whitespacesAndNewlines)
        let container = PostgresContainer(
            host: "127.0.0.1", port: port,
            username: username, password: password, database: database,
            containerID: id, runtime: runtime)
        try await container.waitForReady()
        return container
    }

    /// Stops and removes the container.
    public func stop() async {
        _ = try? await Self.runCommand(runtime, ["rm", "-f", containerID], capture: false)
    }

    /// Polls `pg_isready` (run inside the container) until it succeeds, up
    /// to `timeout`.
    public func waitForReady(timeout: Duration = .seconds(30)) async throws {
        let start = ContinuousClock.now
        while ContinuousClock.now - start < timeout {
            let exit = try await Self.runCommand(
                runtime, ["exec", containerID, "pg_isready", "-U", username, "-d", database],
                capture: false, throwOnNonZero: false)
            if exit == "0" { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw DDSMCPError.upstream("Postgres did not become ready in \(timeout)")
    }

    /// Runs `psql` with the given SQL, used for fixture bootstrapping.
    public func psql(_ sql: String) async throws {
        _ = try await Self.runCommand(
            runtime, ["exec", "-i", containerID, "psql", "-U", username, "-d", database, "-v", "ON_ERROR_STOP=1"],
            capture: false,
            stdin: sql)
    }

    // MARK: - Helpers

    init(
        host: String, port: Int,
        username: String, password: String, database: String,
        containerID: String, runtime: String
    ) {
        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.database = database
        self.containerID = containerID
        self.runtime = runtime
    }

    static func detectRuntime() async -> String? {
        for candidate in ["docker", "podman"] {
            if (try? await runCommand("/usr/bin/env", ["which", candidate], capture: true)) != nil {
                return candidate
            }
        }
        return nil
    }

    static func runCommand(
        _ tool: String,
        _ args: [String],
        capture: Bool,
        stdin: String? = nil,
        throwOnNonZero: Bool = true
    ) async throws -> String {
        let process = Process()
        process.executableURL = URL(
            fileURLWithPath: tool.hasPrefix("/") ? tool : "/usr/bin/env")
        process.arguments = tool.hasPrefix("/") ? args : [tool] + args
        let outPipe = Pipe()
        let errPipe = Pipe()
        if capture {
            process.standardOutput = outPipe
            process.standardError = errPipe
        }
        if let stdin {
            let inPipe = Pipe()
            process.standardInput = inPipe
            try process.run()
            inPipe.fileHandleForWriting.write(Data(stdin.utf8))
            try inPipe.fileHandleForWriting.close()
        } else {
            try process.run()
        }
        process.waitUntilExit()
        if throwOnNonZero, process.terminationStatus != 0 {
            let err =
                capture
                ? (String(data: errPipe.fileHandleForReading.availableData, encoding: .utf8) ?? "")
                : ""
            throw DDSMCPError.upstream(
                "command failed (\(process.terminationStatus)): \(tool) \(args.joined(separator: " ")) — \(err)"
            )
        }
        if !capture { return "\(process.terminationStatus)" }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func freePort() throws -> Int {
        // Ask the kernel for an unused port by binding to 0.
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        guard fd >= 0 else { throw DDSMCPError.upstream("socket() failed") }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = INADDR_ANY.bigEndian
        addr.sin_port = 0
        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { throw DDSMCPError.upstream("bind() failed") }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let getResult = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(fd, $0, &len)
            }
        }
        guard getResult == 0 else { throw DDSMCPError.upstream("getsockname() failed") }
        return Int(UInt16(bigEndian: addr.sin_port))
    }
}

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

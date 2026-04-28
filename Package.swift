// swift-tools-version: 6.1
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let strictConcurrency: [SwiftSetting] = [
    .enableUpcomingFeature("StrictConcurrency"),
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "dds-mcp",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "dds-mcp", targets: ["dds-mcp"]),
        .library(name: "DDSMCPCore", targets: ["DDSMCPCore"]),
        .library(name: "DDSMCPConfig", targets: ["DDSMCPConfig"]),
        .library(name: "DDSMCPPostgres", targets: ["DDSMCPPostgres"]),
        .library(name: "DDSMCPServer", targets: ["DDSMCPServer"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "0.12.0"),
        .package(url: "https://github.com/swift-otel/swift-otel.git", from: "1.0.5"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.11.0"),
        .package(url: "https://github.com/vapor/postgres-nio.git", from: "1.32.0"),
        .package(url: "https://github.com/vapor/jwt-kit.git", from: "5.4.0"),
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.2.0"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", "1.5.0"..<"1.6.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.6.0"),
        .package(url: "https://github.com/apple/swift-metrics.git", from: "2.5.0"),
        .package(url: "https://github.com/apple/swift-distributed-tracing.git", from: "1.2.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.22.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.65.0"),
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.33.0"),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.5.0"),
        .package(url: "https://github.com/swiftlang/swift-docc-plugin.git", from: "1.4.0"),
        .package(url: "https://github.com/ordo-one/package-benchmark.git", from: "1.31.0"),
    ],
    targets: [
        // MARK: - Library targets

        .target(
            name: "DDSMCPCore",
            dependencies: [
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Metrics", package: "swift-metrics"),
                .product(name: "Tracing", package: "swift-distributed-tracing"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "MCP", package: "swift-sdk"),
            ],
            swiftSettings: strictConcurrency
        ),
        .target(
            name: "DDSMCPConfig",
            dependencies: [
                "DDSMCPCore",
                .product(name: "Yams", package: "Yams"),
                .product(name: "Logging", package: "swift-log"),
            ],
            swiftSettings: strictConcurrency
        ),
        .target(
            name: "DDSMCPPostgres",
            dependencies: [
                "DDSMCPCore",
                "DDSMCPConfig",
                .product(name: "PostgresNIO", package: "postgres-nio"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Metrics", package: "swift-metrics"),
                .product(name: "Tracing", package: "swift-distributed-tracing"),
                .product(name: "MCP", package: "swift-sdk"),
            ],
            swiftSettings: strictConcurrency
        ),
        .target(
            name: "DDSMCPServer",
            dependencies: [
                "DDSMCPCore",
                "DDSMCPConfig",
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "JWTKit", package: "jwt-kit"),
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "Metrics", package: "swift-metrics"),
                .product(name: "Tracing", package: "swift-distributed-tracing"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOFoundationCompat", package: "swift-nio"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ],
            swiftSettings: strictConcurrency
        ),

        // MARK: - Executable target

        .executableTarget(
            name: "dds-mcp",
            dependencies: [
                "DDSMCPCore",
                "DDSMCPConfig",
                "DDSMCPPostgres",
                "DDSMCPServer",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
                .product(name: "OTel", package: "swift-otel"),
                .product(name: "Logging", package: "swift-log"),
            ],
            swiftSettings: strictConcurrency
        ),

        // MARK: - Test targets

        .testTarget(
            name: "DDSMCPCoreTests",
            dependencies: ["DDSMCPCore"],
            swiftSettings: strictConcurrency
        ),
        .testTarget(
            name: "DDSMCPConfigTests",
            dependencies: ["DDSMCPConfig"],
            resources: [.copy("Fixtures")],
            swiftSettings: strictConcurrency
        ),
        .testTarget(
            name: "DDSMCPPostgresTests",
            dependencies: ["DDSMCPPostgres"],
            swiftSettings: strictConcurrency
        ),
        .testTarget(
            name: "DDSMCPServerTests",
            dependencies: ["DDSMCPServer"],
            swiftSettings: strictConcurrency
        ),
        .testTarget(
            name: "DDSMCPIntegrationTests",
            dependencies: [
                "DDSMCPCore",
                "DDSMCPConfig",
                "DDSMCPPostgres",
                "DDSMCPServer",
                .product(name: "MCP", package: "swift-sdk"),
            ],
            resources: [.process("Schema.sql")],
            swiftSettings: strictConcurrency
        ),

        // MARK: - Benchmark target

        .executableTarget(
            name: "DDSMCPBenchmarks",
            dependencies: [
                "DDSMCPCore",
                "DDSMCPConfig",
                "DDSMCPPostgres",
                .product(name: "Benchmark", package: "package-benchmark"),
            ],
            path: "Benchmarks/DDSMCPBenchmarks",
            plugins: [
                .plugin(name: "BenchmarkPlugin", package: "package-benchmark")
            ]
        ),
    ]
)

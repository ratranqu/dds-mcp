import Logging
import ServiceLifecycle

import DDSMCPCore

/// A ``Service`` that owns the lifecycle of all configured datasources.
///
/// Starts each datasource (which opens a connection pool, performs schema
/// introspection, and registers its tools and resources), then awaits
/// graceful shutdown and stops them in reverse order.
struct DatasourceLifecycleService: Service {
    let datasources: [any Datasource]
    let tools: ToolRegistry
    let resources: ResourceRegistry
    let logger: Logger

    func run() async throws {
        for ds in datasources {
            logger.info(
                "datasource starting",
                metadata: ["id": .string("\(ds.descriptor.id)")])
            try await ds.start()
            try await ds.register(tools: tools, resources: resources)
            logger.info(
                "datasource started",
                metadata: ["id": .string("\(ds.descriptor.id)")])
        }
        try await gracefulShutdown()
        for ds in datasources.reversed() {
            await ds.stop()
            logger.info(
                "datasource stopped",
                metadata: ["id": .string("\(ds.descriptor.id)")])
        }
    }
}

import ArgumentParser
import Foundation
import Logging
import MCP
import OTel
import ServiceLifecycle

@main
struct DDSMCPCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "dds-mcp",
        abstract: "MCP server for querying datasources",
        version: "0.0.1",
        subcommands: [Serve.self],
        defaultSubcommand: Serve.self)
}

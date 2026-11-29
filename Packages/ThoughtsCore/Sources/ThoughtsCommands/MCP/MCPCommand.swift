import ArgumentParser
import Foundation

struct MCPCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "mcp",
    abstract: "Serve thoughts over MCP, on standard input and output or on local HTTP.")

  @Flag(help: "Serve on this Mac over HTTP, for clients that connect by address.") var http = false
  @Option(help: "The port for --http. Defaults to 7391.") var port: Int?
  @Flag(help: "Print the token that HTTP clients send, then exit.") var showToken = false

  func validate() throws {
    if port != nil, !http { throw ValidationError("--port needs --http") }
    if let port, !(1...65535).contains(port) {
      throw ValidationError("--port must be a number from 1 to 65535")
    }
    if http, showToken { throw ValidationError("Pass only one of --http and --show-token") }
  }

  func run() async throws {
    do {
      let environment = try CommandEnvironment.live()
      let support = environment.location.supportFolder
      if showToken {
        environment.out(try MCPToken.load(from: support))
      } else if http {
        let host = try await HTTPHost.bind(
          port: port ?? HTTPHost.defaultPort, token: try MCPToken.load(from: support),
          server: ThoughtsMCPServer(environment: environment))
        environment.err("Serving thoughts at \(host.url)")
        try await host.run()
      } else {
        try await ThoughtsMCPServer(environment: environment).run()
      }
    } catch {
      FileHandle.standardError.write(Data((errorMessage(for: error) + "\n").utf8))
      throw ExitCode(ThoughtsCommands.exitCode(for: error))
    }
  }
}

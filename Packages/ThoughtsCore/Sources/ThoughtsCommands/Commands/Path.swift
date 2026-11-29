import ArgumentParser
import ThoughtsCore

struct PathCommand: EnvironmentCommand {
  static let configuration = CommandConfiguration(
    commandName: "path", abstract: "Print the file path of a thought, or of its image.")

  @Argument(help: "A thought ID, or the first 4 or more characters of one.") var id: String

  func execute(in environment: CommandEnvironment) async throws {
    environment.out(try Self.path(matching: id, in: environment))
  }

  static func path(matching id: String, in environment: CommandEnvironment) throws -> String {
    let (lookup, store, _) = try environment.lookup()
    return CopyFormat.path(of: try lookup.find(id), store: store).path
  }
}

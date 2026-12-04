import ArgumentParser
import Foundation
import ThoughtsCore

struct DeleteCommand: EnvironmentCommand {
  static let configuration = CommandConfiguration(
    commandName: "delete", abstract: "Move a thought and its image to the Trash.")

  @Argument(help: "The whole ID of the thought.") var id: String

  func execute(in environment: CommandEnvironment) async throws {
    for name in try Self.delete(id, in: environment).trashed { environment.out(name) }
  }

  static func delete(
    _ id: String, in environment: CommandEnvironment
  ) throws -> (id: String, trashed: [String]) {
    let (lookup, _, _) = try environment.lookup()
    let store = ThoughtStore(
      folder: try environment.location.resolve(), trash: environment.trash)
    let thought = try lookup.find(id, allowsPrefix: false)
    let moved = try store.delete(thought)
    return (thought.id.rawValue, moved.map(\.original.lastPathComponent))
  }
}

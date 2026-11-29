import ArgumentParser
import Foundation
import ThoughtsCore

struct EditCommand: EnvironmentCommand {
  static let configuration = CommandConfiguration(
    commandName: "edit", abstract: "Replace the text of a thought, or the note of an image.")

  @Argument(help: "A thought ID, or the first 4 or more characters of one.") var id: String
  @Option(help: "The new text. Without it, the text comes from stdin.") var text: String?
  @Flag(help: "Print JSON.") var json = false

  func execute(in environment: CommandEnvironment) async throws {
    guard let text = try text ?? environment.stdin() else {
      throw ValidationError("Pass --text, or pipe text in")
    }
    let (thought, store) = try Self.edit(
      matching: id, text: text, version: nil, in: environment)
    environment.out(
      json ? try Output.json(ThoughtRecord(thought, store: store)) : thought.id.rawValue)
  }

  static func edit(
    matching id: String, text: String, version: String?, in environment: CommandEnvironment
  ) throws -> (Thought, ThoughtStore) {
    let (lookup, store, _) = try environment.lookup()
    let thought = try lookup.find(id)
    if let version, version != thought.version.token {
      throw ThoughtsError.changedOnDisk(thought.id)
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if case .text = thought.content, trimmed.isEmpty {
      throw ValidationError("The new text is empty")
    }
    return (try store.setText(trimmed, of: thought), store)
  }
}

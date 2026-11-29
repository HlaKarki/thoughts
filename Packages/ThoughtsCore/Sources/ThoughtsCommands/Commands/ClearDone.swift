import ArgumentParser
import Foundation
import ThoughtsCore

struct ClearDoneCommand: EnvironmentCommand {
  static let configuration = CommandConfiguration(
    commandName: "clear-done", abstract: "Clear done thoughts from the list. Their files stay.")

  func execute(in environment: CommandEnvironment) async throws {
    for id in try Self.clear(in: environment) { environment.out(id.rawValue) }
  }

  static func clear(in environment: CommandEnvironment) throws -> [ThoughtID] {
    let store = ThoughtStore(folder: try environment.location.resolve())
    var cleared: [Thought] = []
    do {
      try store.clearingDone(landing: &cleared)
    } catch {
      guard !cleared.isEmpty else { throw error }
      let ids = cleared.map(\.id.rawValue).joined(separator: ", ")
      throw ThoughtsError.io("\(errorMessage(for: error)). Already cleared: \(ids)")
    }
    return cleared.map(\.id)
  }
}

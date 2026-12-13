import ArgumentParser
import ThoughtsCore

struct ListCommand: EnvironmentCommand {
  static let configuration = CommandConfiguration(
    commandName: "list", abstract: "List thoughts, open ones by default.")

  @Flag(help: "Show thoughts that are not done.") var open = false
  @Flag(help: "Show thoughts that are done.") var done = false
  @Flag(help: "Show every thought.") var all = false
  @Option(
    name: .customLong("label"), help: "Show thoughts with this label. Repeat to match any of them.")
  var labels: [String] = []
  @OptionGroup var paging: PageOptions
  @Flag(help: "Print JSON.") var json = false

  func validate() throws {
    guard [open, done, all].filter({ $0 }).count <= 1 else {
      throw ValidationError("Pass only one of --open, --done and --all")
    }
  }

  func execute(in environment: CommandEnvironment) async throws {
    let (page, store) = try Self.thoughts(
      state: all ? .all : done ? .done : .open, labels: labels, request: try paging.request(),
      in: environment)
    let thoughts = page.thoughts.reversed()
    if json {
      environment.out(try Output.json(thoughts.map { ThoughtRecord($0, store: store) }))
    } else {
      for thought in thoughts { environment.out(Output.row(thought)) }
    }
  }

  static func thoughts(
    state: ListState, labels: [String] = [], request: PageRequest,
    in environment: CommandEnvironment
  ) throws -> (page: ThoughtPage, store: ThoughtStore) {
    let (store, index, sync) = try environment.open()
    _ = try sync.reconcile(nil)
    let entries = try index.entries(includeCleared: state == .all)
    let wanted = Set(labels.map(LabelRules.key))
    let page = try ThoughtPage(entries, request: request) { thought in
      if !wanted.isEmpty && !thought.tags.contains(where: { wanted.contains(LabelRules.key($0)) }) {
        return false
      }
      return switch state {
      case .all: true
      case .done: thought.done != nil
      case .open: thought.done == nil
      }
    }
    return (page, store)
  }
}

enum ListState: String {
  case open
  case done
  case all
}

import ArgumentParser
import ThoughtsCore

struct SearchCommand: EnvironmentCommand {
  static let configuration = CommandConfiguration(
    commandName: "search", abstract: "Search thoughts, including text in screenshots.")

  @Argument(help: "The words to look for.") var query: [String]
  @OptionGroup var paging: PageOptions
  @Flag(help: "Print JSON.") var json = false

  func execute(in environment: CommandEnvironment) async throws {
    let found = try await Self.find(
      query.joined(separator: " "), request: try paging.request(), waiting: nil,
      recognizer: BackgroundRecognizer(), in: environment)
    let thoughts = found.page.thoughts.reversed()
    if json {
      environment.out(try Output.json(thoughts.map { ThoughtRecord($0, store: found.store) }))
    } else {
      for thought in thoughts { environment.out(Output.row(thought)) }
    }
  }

  struct Found {
    let page: ThoughtPage
    let excerpts: [ThoughtID: String]
    let unreadImages: Int
    let store: ThoughtStore
  }

  static func find(
    _ query: String, request: PageRequest, waiting limit: Duration?,
    recognizer: BackgroundRecognizer, in environment: CommandEnvironment
  ) async throws -> Found {
    guard !SearchQuery(query).isEmpty else {
      throw ValidationError("The search needs a word, a quoted phrase or a filter like is:open")
    }
    let (store, index, sync) = try environment.open()
    _ = try sync.reconcile(nil)
    let unread = try await recognizer.wait(upTo: limit, in: environment)
    let matches = Set(try index.search(query))
    let page = try ThoughtPage(try index.entries(includeCleared: true), request: request) {
      matches.contains($0.id)
    }
    return Found(
      page: page,
      excerpts: try index.imageTextExcerpts(for: page.thoughts.map(\.id), query: query),
      unreadImages: unread,
      store: store)
  }
}

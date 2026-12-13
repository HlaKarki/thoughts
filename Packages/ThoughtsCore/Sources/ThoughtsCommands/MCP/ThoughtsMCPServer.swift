import ArgumentParser
import Foundation
import MCP
import ThoughtsCore

public struct ThoughtsMCPServer: Sendable {
  private let environment: CommandEnvironment
  private let recognizer = BackgroundRecognizer()
  private let watch: ResourceWatch
  private let imageWait: Duration

  public init(environment: CommandEnvironment, imageWait: Duration = .seconds(5)) {
    self.imageWait = imageWait
    var guarded = environment
    guarded.stdin = { nil }
    guarded.out = environment.err
    self.environment = guarded
    watch = ResourceWatch(environment: guarded)
  }

  public func tools() -> [Tool] { ToolCatalog.all }

  public func call(
    _ name: String, arguments: [String: Value], clientName: String?
  ) async -> CallTool.Result {
    do {
      return try await perform(name, arguments: arguments, clientName: clientName).result
    } catch {
      return CallTool.Result(
        content: [.text(text: Self.message(for: error), annotations: nil, _meta: nil)],
        isError: true)
    }
  }

  public func run(transport: any Transport = StdioTransport()) async throws {
    await (try await start(transport: transport)).finish()
  }

  struct Running: Sendable {
    fileprivate let server: Server
    fileprivate let watch: ResourceWatch
    fileprivate let session: UUID

    func finish() async {
      await server.waitUntilCompleted()
      await watch.end(session)
      await server.stop()
    }
  }

  func start(transport: any Transport) async throws -> Running {
    let server = Server(
      name: "thoughts", version: environment.version, instructions: ToolCatalog.instructions,
      capabilities: .init(
        resources: .init(subscribe: true, listChanged: true), tools: .init(listChanged: false)))
    let client = ClientName()
    let session = UUID()
    let tools = tools()
    await server.withMethodHandler(ListTools.self) { _ in ListTools.Result(tools: tools) }
    await server.withMethodHandler(CallTool.self) { parameters in
      await self.call(
        parameters.name, arguments: parameters.arguments ?? [:], clientName: client.value)
    }
    await serveResources(on: server, session: session)
    let ordered = await DrainingTransport.wrapping(transport) { name in
      if client.value == nil { client.value = name }
    }
    try await server.start(transport: ordered)
    return Running(server: server, watch: watch, session: session)
  }

  private func serveResources(on server: Server, session: UUID) async {
    let resources = ThoughtResources(environment: environment)
    let watch = watch
    let begin = { @Sendable [weak server] in
      guard let server else { return }
      await watch.begin(session) { [weak server] notice in
        switch notice {
        case .listChanged: try? await server?.notify(ResourceListChangedNotification.message())
        case .updated(let id):
          try? await server?.notify(
            ResourceUpdatedNotification.message(.init(uri: ThoughtResources.uri(of: id))))
        }
      }
    }
    await server.withMethodHandler(ListResources.self) { parameters in
      await begin()
      return try resources.list(cursor: parameters.cursor)
    }
    await server.withMethodHandler(ListResourceTemplates.self) { _ in
      ListResourceTemplates.Result(templates: [ThoughtResources.template])
    }
    await server.withMethodHandler(ReadResource.self) { try resources.read($0.uri) }
    await server.withMethodHandler(ResourceSubscribe.self) { parameters in
      let id = try resources.find(parameters.uri).thought.id
      await begin()
      await watch.subscribe(session, to: id)
      return Empty()
    }
    await server.withMethodHandler(ResourceUnsubscribe.self) { parameters in
      if let id = ThoughtResources.id(in: parameters.uri) {
        await watch.unsubscribe(session, from: id)
      }
      return Empty()
    }
  }

  private static func message(for error: Error) -> String {
    switch error {
    case ThoughtsError.changedOnDisk(let id):
      "Thought \(id) changed after you read it. Call show_thought, then try again"
    default: errorMessage(for: error)
    }
  }

  private func perform(
    _ name: String, arguments values: [String: Value], clientName: String?
  ) async throws -> ToolReply {
    guard let tool = tools().first(where: { $0.name == name }) else {
      throw ValidationError("Unknown tool \(name)")
    }
    let arguments = try ToolArguments(values, for: tool)
    switch name {
    case "list_thoughts":
      let state = try arguments.optionalString("state") ?? ListState.open.rawValue
      guard let state = ListState(rawValue: state) else {
        throw ValidationError("state must be open, done or all")
      }
      let (page, store) = try ListCommand.thoughts(
        state: state, labels: try arguments.optionalStrings("labels"),
        request: try arguments.page(), in: environment)
      return try ToolReply(PageReply(page, store: store))
    case "add_thought":
      let input = AddInput(
        text: try arguments.optionalString("text"),
        imagePath: try arguments.optionalString("image_path"),
        imageData: try arguments.optionalString("image_data"),
        note: try arguments.optionalString("note"),
        url: try arguments.optionalString("url"),
        title: try arguments.optionalString("title"),
        labels: try arguments.optionalStrings("labels"))
      let (thought, store) = try AddCommand.add(
        input, names: .tool, app: clientName ?? "MCP", in: environment)
      return try ToolReply(AgentThought(ThoughtRecord(thought, store: store)))
    case "show_thought":
      return try await show(try arguments.requiredString("id"))
    case "thought_path":
      return try ToolReply(
        PathReply(
          path: try PathCommand.path(
            matching: try arguments.requiredString("id"), in: environment)))
    case "edit_thought":
      let (thought, store) = try EditCommand.edit(
        matching: try arguments.requiredString("id"),
        text: try arguments.requiredString("text"),
        version: try arguments.requiredString("version"),
        in: environment)
      return try ToolReply(AgentThought(ThoughtRecord(thought, store: store)))
    case "mark_done":
      let (thought, store) = try DoneCommand.mark(
        matching: try arguments.requiredString("id"),
        done: try arguments.optionalBool("done") ?? true,
        in: environment)
      return try ToolReply(AgentThought(ThoughtRecord(thought, store: store)))
    case "clear_done":
      return try ToolReply(
        ClearReply(cleared: try ClearDoneCommand.clear(in: environment).map(\.rawValue)))
    case "delete_thought":
      let (id, trashed) = try DeleteCommand.delete(
        try arguments.requiredString("id"), in: environment)
      return try ToolReply(DeleteReply(id: id, trashed: trashed))
    case "search_thoughts":
      let found = try await SearchCommand.find(
        try arguments.requiredString("query"), request: try arguments.page(),
        waiting: imageWait, recognizer: recognizer, in: environment)
      return try ToolReply(
        PageReply(
          found.page, store: found.store, excerpts: found.excerpts,
          pendingImages: found.unreadImages))
    default:
      throw ValidationError("Unknown tool \(name)")
    }
  }

  private func show(_ id: String) async throws -> ToolReply {
    let (lookup, store, index) = try environment.lookup()
    let thought = try lookup.find(id)
    var reply = AgentThought(ThoughtRecord(thought, store: store))
    guard let image = store.imageURL(of: thought) else { return try ToolReply(reply) }
    var text = try index.recognizedText(of: thought.id)
    if text == nil {
      _ = try await recognizer.wait(upTo: imageWait, in: environment)
      text = try index.recognizedText(of: thought.id)
    }
    reply.imageText = text
    if text == nil { reply.imageTextPending = true }
    return try ToolReply(reply, image: ImagePreview.jpeg(of: image))
  }
}

private final class ClientName: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: String?

  var value: String? {
    get { lock.withLock { stored } }
    set { lock.withLock { stored = newValue } }
  }
}

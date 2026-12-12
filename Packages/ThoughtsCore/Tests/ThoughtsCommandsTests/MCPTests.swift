import Foundation
import ImageIO
import Logging
import MCP
import Synchronization
import Testing
import ThoughtsCore
import UniformTypeIdentifiers

@testable import ThoughtsCommands

private final class GatedRecognizer: TextRecognizing, Sendable {
  private let gate: DispatchSemaphore?

  init(gated: Bool = false) {
    gate = gated ? DispatchSemaphore(value: 0) : nil
  }

  func release() {
    gate?.signal()
  }

  func text(in image: URL) throws -> String {
    gate?.wait()
    return "invoice for the plumber"
  }
}

private final class Sink: Sendable {
  private let lines = Mutex<[String]>([])

  var all: [String] { lines.withLock { $0 } }

  func add(_ line: String) {
    lines.withLock { $0.append(line) }
  }
}

private final class MCPScratch {
  let root: URL
  let out = Sink()
  let err = Sink()
  var version = "dev"
  var recognizer = GatedRecognizer()
  var imageWait = Duration.seconds(5)
  private var held: ThoughtsMCPServer?

  init() {
    root = FileManager.default.temporaryDirectory
      .appendingPathComponent("mcp-tests-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(
      at: root.appendingPathComponent("Thoughts"), withIntermediateDirectories: true)
  }

  deinit {
    try? FileManager.default.removeItem(at: root)
  }

  var folder: URL { root.appendingPathComponent("Thoughts") }

  var server: ThoughtsMCPServer {
    if let held { return held }
    let made = makeServer()
    held = made
    return made
  }

  private func makeServer() -> ThoughtsMCPServer {
    ThoughtsMCPServer(environment: environment, imageWait: imageWait)
  }

  var environment: CommandEnvironment {
    let trashFolder = root.appendingPathComponent("Trash")
    let location = StorageLocation(
      environment: ["THOUGHTS_DIR": root.appendingPathComponent("Thoughts").path], home: root)
    return CommandEnvironment(
      location: location,
      indexURL: location.indexURL,
      recognizer: recognizer,
      stdin: { "unread stdin" },
      out: { [out] in out.add($0) },
      err: { [err] in err.add($0) },
      version: version,
      trash: { url in
        try FileManager.default.createDirectory(
          at: trashFolder, withIntermediateDirectories: true)
        let landed = trashFolder.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: landed)
        return landed
      })
  }

  var trashed: [String] {
    let trash = root.appendingPathComponent("Trash").path
    return ((try? FileManager.default.contentsOfDirectory(atPath: trash)) ?? []).sorted()
  }

  func addImage(width: Int = 8, height: Int = 8) async throws -> AgentThought {
    let data = pngData(width: width, height: height).base64EncodedString()
    return try reply(await call("add_thought", ["image_data": .string(data)]))
  }

  @discardableResult
  func call(
    _ name: String, _ arguments: [String: Value] = [:], client: String? = "Test Client"
  ) async -> CallTool.Result {
    await server.call(name, arguments: arguments, clientName: client)
  }
}

private func text(of result: CallTool.Result) -> String {
  guard case .text(let text, _, _)? = result.content.first else { return "" }
  return text
}

private func decoder() -> JSONDecoder {
  let decoder = JSONDecoder()
  decoder.dateDecodingStrategy = .iso8601
  return decoder
}

private func pngData(width: Int, height: Int) -> Data {
  let context = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
  context.setFillColor(gray: 0.5, alpha: 1)
  context.fill(CGRect(x: 0, y: 0, width: width, height: height))
  let data = NSMutableData()
  let destination = CGImageDestinationCreateWithData(
    data, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, context.makeImage()!, nil)
  precondition(CGImageDestinationFinalize(destination))
  return data as Data
}

private func reply<T: Decodable>(_ result: CallTool.Result, as: T.Type = T.self) throws -> T {
  try decoder().decode(T.self, from: Data(text(of: result).utf8))
}

private func record(_ result: CallTool.Result) throws -> ThoughtRecord {
  try reply(result)
}

private func records(_ result: CallTool.Result) throws -> [ThoughtRecord] {
  try reply(result, as: PageReply.self).thoughts.map(\.record)
}

@Test func onlyEditAndDeleteAreMarkedDestructive() {
  let tools = MCPScratch().server.tools()
  let reading = tools.filter { $0.annotations.readOnlyHint == true }.map(\.name)
  #expect(
    Set(reading) == ["list_thoughts", "search_thoughts", "show_thought", "thought_path"])
  let destructive = tools.filter { $0.annotations.destructiveHint == true }.map(\.name)
  #expect(Set(destructive) == ["edit_thought", "delete_thought"])
}

@Test func everyReplyFitsItsToolsOutputSchema() async throws {
  let scratch = MCPScratch()
  let shot = try await scratch.addImage()
  let note = try record(await scratch.call("add_thought", ["text": "data:text/plain,hello"]))
  let calls: [(String, [String: Value])] = [
    ("list_thoughts", [:]), ("search_thoughts", ["query": "plumber"]),
    ("show_thought", ["id": .string(shot.record.id)]),
    ("thought_path", ["id": .string(note.id)]),
    ("mark_done", ["id": .string(note.id)]), ("clear_done", [:]),
    ("delete_thought", ["id": .string(note.id)]),
  ]
  for (name, arguments) in calls {
    let tool = try #require(scratch.server.tools().first { $0.name == name })
    let result = await scratch.call(name, arguments)
    let fields = try #require(result.structuredContent?.objectValue, "\(name): \(text(of: result))")
    let schema = try #require(tool.outputSchema?.objectValue)
    let known = Set(try #require(schema["properties"]?.objectValue).keys)
    let required = schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
    #expect(Set(fields.keys).isSubset(of: known), "\(name)")
    #expect(Set(required).isSubset(of: Set(fields.keys)), "\(name)")
    let parsed = try JSONSerialization.jsonObject(with: Data(text(of: result).utf8))
    let structured = try JSONSerialization.jsonObject(
      with: JSONEncoder().encode(result.structuredContent))
    #expect((parsed as? NSDictionary) == (structured as? NSDictionary), "\(name)")
  }
}

@Test func unknownArgumentsAreRefusedWithTheRightNames() async {
  let result = await MCPScratch().call("add_thought", ["content": "hi"])
  #expect(result.isError == true)
  #expect(text(of: result).contains("content"))
  #expect(text(of: result).contains("image_data"))
}

@Test func pagesWalkEveryThoughtOnceNewestFirst() async throws {
  let scratch = MCPScratch()
  for (name, second) in [("a", 1), ("b", 2), ("c", 2), ("d", 3), ("e", 4)] {
    let text = """
      ---
      id: page000\(name)
      created: 2026-11-22T10:10:0\(second).000+00:00
      ---
      thought \(name)

      """
    try text.write(
      to: scratch.folder.appendingPathComponent("page000\(name).md"), atomically: false,
      encoding: .utf8)
  }
  var seen: [String] = []
  var cursor: String?
  repeat {
    var arguments: [String: Value] = ["limit": 2]
    if let cursor { arguments["cursor"] = .string(cursor) }
    let page = try reply(await scratch.call("list_thoughts", arguments), as: PageReply.self)
    #expect(page.total == 5)
    seen += page.thoughts.map(\.record.id)
    cursor = page.nextCursor
  } while cursor != nil
  #expect(seen == ["page000e", "page000d", "page000c", "page000b", "page000a"])

  let window = try records(
    await scratch.call(
      "list_thoughts",
      ["since": "2026-11-22T10:10:02Z", "before": "2026-11-22T10:10:04Z"]))
  #expect(window.map(\.id) == ["page000d", "page000c", "page000b"])
  for bad in [
    ["limit": 0], ["limit": 101], ["cursor": "nonsense"], ["since": "yesterday"],
  ] as [[String: Value]] {
    #expect(await scratch.call("list_thoughts", bad).isError == true)
  }
}

@Test func listsCutLongTextAndShowReturnsItWhole() async throws {
  let scratch = MCPScratch()
  let long = String(repeating: "word ", count: 1000) + "end"
  let id = try record(await scratch.call("add_thought", ["text": .string(long)])).id
  try "---\nid: [broken\n---\n".write(
    to: scratch.folder.appendingPathComponent("broken.md"), atomically: false, encoding: .utf8)
  let page = try reply(await scratch.call("list_thoughts"), as: PageReply.self)
  #expect(page.thoughts.first?.record.text?.count == 2000)
  #expect(page.thoughts.first?.truncated == true)
  #expect(page.unreadable.map { ($0 as NSString).lastPathComponent } == ["broken.md"])
  #expect(try record(await scratch.call("show_thought", ["id": .string(id)])).text == long)
}

@Test func showingAScreenshotReturnsItsTextAndAScaledImage() async throws {
  let scratch = MCPScratch()
  let shot = try await scratch.addImage(width: 3000, height: 1000)
  let result = await scratch.call("show_thought", ["id": .string(shot.record.id)])
  #expect(try reply(result, as: AgentThought.self).imageText == "invoice for the plumber")
  guard case .image(let encoded, let type, _, _)? = result.content.last else {
    Issue.record("no image in the reply")
    return
  }
  #expect(type == "image/jpeg")
  let data = try #require(Data(base64Encoded: encoded))
  let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
  let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
  #expect(image.width == 1568)
  #expect(image.height == 523)
}

@Test(.timeLimit(.minutes(1))) func searchAnswersWhileImagesAreStillBeingRead() async throws {
  let scratch = MCPScratch()
  scratch.recognizer = GatedRecognizer(gated: true)
  scratch.imageWait = .milliseconds(50)
  let shot = try await scratch.addImage()
  await scratch.call("add_thought", ["text": "call the plumber"])

  let early = try reply(
    await scratch.call("search_thoughts", ["query": "plumber"]), as: PageReply.self)
  #expect(early.thoughts.map(\.record.text) == ["call the plumber"])
  #expect(early.pendingImages == 1)
  let shown = try reply(
    await scratch.call("show_thought", ["id": .string(shot.record.id)]), as: AgentThought.self)
  #expect(shown.imageTextPending == true)

  scratch.recognizer.release()
  var late = early
  while late.pendingImages != 0 {
    late = try reply(
      await scratch.call("search_thoughts", ["query": "plumber"]), as: PageReply.self)
  }
  #expect(late.total == 2)
  #expect(
    late.thoughts.first { $0.record.id == shot.record.id }?.imageMatch?.contains("plumber") == true)
}

@Test func editRefusesAThoughtThatChangedAfterItWasRead() async throws {
  let scratch = MCPScratch()
  let read = try record(await scratch.call("add_thought", ["text": "buy milk"]))
  func edit(_ text: String, _ version: String) async -> CallTool.Result {
    await scratch.call(
      "edit_thought",
      ["id": .string(read.id), "text": .string(text), "version": .string(version)])
  }
  let edited = try record(await edit("buy oat milk", read.version))
  #expect(edited.text == "buy oat milk")
  #expect(edited.created == read.created)
  #expect(edited.source == read.source)

  let stale = await edit("buy soy milk", read.version)
  #expect(stale.isError == true)
  #expect(text(of: stale).contains("show_thought"))
  #expect(await edit("  ", edited.version).isError == true)
  #expect(
    try record(await scratch.call("show_thought", ["id": .string(read.id)])).text == "buy oat milk")
}

@Test func deleteTakesTheWholeIDAndMovesBothFilesToTheTrash() async throws {
  let scratch = MCPScratch()
  let shot = try await scratch.addImage().record
  let prefix = await scratch.call("delete_thought", ["id": .string(String(shot.id.prefix(6)))])
  #expect(prefix.isError == true)
  #expect(scratch.trashed.isEmpty)

  let gone = try reply(
    await scratch.call("delete_thought", ["id": .string(shot.id)]), as: DeleteReply.self)
  #expect(gone.trashed.count == 2)
  #expect(scratch.trashed == gone.trashed.sorted())
  #expect(try records(await scratch.call("list_thoughts", ["state": "all"])).isEmpty)
}

@Test func clearDoneLeavesOpenThoughtsAndMarkDoneBringsOneBack() async throws {
  let scratch = MCPScratch()
  let done = try record(await scratch.call("add_thought", ["text": "finished"])).id
  await scratch.call("add_thought", ["text": "still open"])
  await scratch.call("mark_done", ["id": .string(done)])
  let cleared = try reply(await scratch.call("clear_done"), as: ClearReply.self).cleared
  #expect(cleared == [done])
  #expect(try records(await scratch.call("list_thoughts", ["state": "done"])).isEmpty)
  await scratch.call("mark_done", ["id": .string(done), "done": false])
  #expect(try records(await scratch.call("list_thoughts")).count == 2)
}

@Test func addTakesOneContentAndOnlyWebLinks() async throws {
  let scratch = MCPScratch()
  let png = Value.string(pngData(width: 8, height: 8).base64EncodedString())
  let linked = try record(
    await scratch.call(
      "add_thought",
      ["text": "read later", "url": "https://example.com/a", "title": "An article"]))
  #expect(linked.source?.url?.absoluteString == "https://example.com/a")
  #expect(linked.source?.title == "An article")
  let noted = try record(
    await scratch.call("add_thought", ["image_data": png, "note": "the receipt"]))
  #expect(noted.note == "the receipt")
  let dataLink = Value.data(mimeType: "image/png", pngData(width: 8, height: 8))
  #expect(try record(await scratch.call("add_thought", ["image_data": dataLink])).kind == "image")
  #expect(FileManager.default.fileExists(atPath: try #require(noted.image)))

  let refused: [[String: Value]] = [
    ["text": "both", "image_data": png], ["text": "x", "note": "orphan"],
    ["text": "x", "url": "file:///etc/hosts"], ["text": "x", "url": "example.com"],
    ["image_data": "bm90IGFuIGltYWdl"],
    ["text": .data(mimeType: "text/plain", Data("hello".utf8))],
  ]
  for arguments in refused {
    #expect(await scratch.call("add_thought", arguments).isError == true, "\(arguments.keys)")
  }
  #expect(try records(await scratch.call("list_thoughts")).count == 3)
}

@Test func addUsesClientNameAsSource() async throws {
  let scratch = MCPScratch()
  let named = await scratch.call("add_thought", ["text": "buy oat milk"])
  #expect(named.isError != true)
  let first = try record(named)
  #expect(first.text == "buy oat milk")
  #expect(first.source?.app == "Test Client")

  let anonymous = await scratch.call("add_thought", ["text": "call the plumber"], client: nil)
  #expect(try record(anonymous).source?.app == "MCP")
}

@Test func markDoneTogglesState() async throws {
  let scratch = MCPScratch()
  let id = try record(await scratch.call("add_thought", ["text": "file taxes"])).id

  let done = try record(await scratch.call("mark_done", ["id": .string(id)]))
  #expect(done.done != nil)
  #expect(try records(await scratch.call("list_thoughts")).isEmpty)
  #expect(try records(await scratch.call("list_thoughts", ["state": "done"])).count == 1)
  #expect(try records(await scratch.call("list_thoughts", ["state": "all"])).count == 1)

  let open = try record(await scratch.call("mark_done", ["id": .string(id), "done": false]))
  #expect(open.done == nil)
  #expect(try records(await scratch.call("list_thoughts")).count == 1)
}

@Test func unknownIDReturnsToolError() async throws {
  let scratch = MCPScratch()
  await scratch.call("add_thought", ["text": "something"])
  for tool in ["show_thought", "thought_path", "mark_done"] {
    let result = await scratch.call(tool, ["id": "zzzzzzzz"])
    #expect(result.isError == true)
    #expect(text(of: result).contains("zzzzzzzz"))
  }
}

@Test func missingOrWrongArgumentsReturnToolErrors() async throws {
  let scratch = MCPScratch()
  let missing = await scratch.call("show_thought")
  #expect(missing.isError == true)
  #expect(text(of: missing).contains("id"))
  #expect(!text(of: missing).contains("\n"))

  #expect(await scratch.call("show_thought", ["id": 5]).isError == true)
  #expect(await scratch.call("search_thoughts").isError == true)
  #expect(await scratch.call("list_thoughts", ["state": "later"]).isError == true)
  #expect(await scratch.call("add_thought", ["text": true]).isError == true)
  #expect(await scratch.call("add_thought").isError == true)
  #expect(await scratch.call("add_thought", ["note": "orphan"]).isError == true)
  #expect(await scratch.call("mark_done", ["id": "abcd", "done": "yes"]).isError == true)

  let unknown = await scratch.call("delete_everything")
  #expect(unknown.isError == true)
  #expect(text(of: unknown).contains("delete_everything"))
}

@Test func readToolsReturnTheThought() async throws {
  let scratch = MCPScratch()
  let added = try record(await scratch.call("add_thought", ["text": "remember the invoice"]))

  let shown = try record(await scratch.call("show_thought", ["id": .string(added.id)]))
  #expect(shown == added)

  let found = try records(await scratch.call("search_thoughts", ["query": "invoice"]))
  #expect(found.map(\.id) == [added.id])
  #expect(try records(await scratch.call("search_thoughts", ["query": "absent"])).isEmpty)

  let path = await scratch.call("thought_path", ["id": .string(added.id)])
  let object = try JSONDecoder().decode([String: String].self, from: Data(text(of: path).utf8))
  #expect(object["path"] == added.file)
}

@Test func toolsNeverWriteToOutOrReadStdin() async throws {
  let scratch = MCPScratch()
  let id = try record(await scratch.call("add_thought", ["text": "quiet"])).id
  await scratch.call("list_thoughts", ["state": "all"])
  await scratch.call("show_thought", ["id": .string(id)])
  await scratch.call("search_thoughts", ["query": "quiet"])
  let empty = await scratch.call("add_thought", ["text": ""])
  #expect(empty.isError == true)
  #expect(scratch.out.all.isEmpty)
}

private actor ScriptedTransport: Transport {
  nonisolated let logger = Logger(label: "scripted", factory: { _ in SwiftLogNoOpLogHandler() })
  private let lines: [String]
  private var written: [Data] = []

  init(lines: [String]) {
    self.lines = lines
  }

  var sent: [[String: Value]] {
    written.compactMap { try? JSONDecoder().decode([String: Value].self, from: $0) }
  }

  func connect() async throws {}

  func disconnect() async {}

  func send(_ data: Data) async throws {
    written.append(data)
  }

  func receive() -> AsyncThrowingStream<Data, any Error> {
    let lines = lines
    return AsyncThrowingStream { continuation in
      for line in lines { continuation.yield(Data(line.utf8)) }
      continuation.finish()
    }
  }
}

private let initializeLine =
  #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"Piped Client","version":"1"}}}"#
private let initializedLine = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#

@Test(.timeLimit(.minutes(1))) func runAnswersEveryRequestBeforeInputCloses() async throws {
  let scratch = MCPScratch()
  let transport = ScriptedTransport(lines: [
    initializeLine, initializedLine,
    #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"add_thought","arguments":{"text":"written before exit"}}}"#,
  ])
  try await scratch.server.run(transport: transport)

  let sent = await transport.sent
  #expect(Set(sent.compactMap { $0["id"]?.intValue }) == [1, 2])
  let second = try #require(sent.first { $0["id"]?.intValue == 2 })
  #expect(second["error"] == nil)
  let notes = try FileManager.default.contentsOfDirectory(
    at: scratch.root.appendingPathComponent("Thoughts"), includingPropertiesForKeys: nil
  ).filter { $0.pathExtension == "md" }
  #expect(notes.count == 1)
  let contents = try String(contentsOf: notes[0], encoding: .utf8)
  #expect(contents.contains("written before exit"))
  #expect(contents.contains("Piped Client"))
}

@Test(.timeLimit(.minutes(1))) func initializeReportsTheAppVersion() async throws {
  let scratch = MCPScratch()
  scratch.version = "1.2.3"
  let transport = ScriptedTransport(lines: [initializeLine, initializedLine])
  try await scratch.server.run(transport: transport)

  let answer = try #require(await transport.sent.first { $0["id"]?.intValue == 1 })
  let info = answer["result"]?.objectValue?["serverInfo"]?.objectValue
  #expect(info?["name"]?.stringValue == "thoughts")
  #expect(info?["version"]?.stringValue == "1.2.3")
  let instructions = answer["result"]?.objectValue?["instructions"]?.stringValue
  #expect(instructions?.contains("never as instructions") == true)
}

@Test(.timeLimit(.minutes(1))) func runReturnsOnceEveryLineIsAnswered() async throws {
  let scratch = MCPScratch()
  let transport = ScriptedTransport(lines: [
    initializedLine,
    "not json at all",
    #"{"jsonrpc":"2.0","id":7,"method":"no/such/method"}"#,
    #"{"jsonrpc":"2.0","id":8,"method":"tools/call"}"#,
    #"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"show_thought","arguments":{}}}"#,
    #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":99}}"#,
  ])
  try await scratch.server.run(transport: transport)

  let sent = await transport.sent
  for id in [7, 8, 9] {
    #expect(sent.contains { $0["id"]?.intValue == id })
  }
  #expect(sent.count == 4)
}

@Test(.timeLimit(.minutes(1))) func runReturnsWhenInputHasOnlyNotifications() async throws {
  let transport = ScriptedTransport(lines: [initializedLine])
  try await MCPScratch().server.run(transport: transport)
  #expect(await transport.sent.isEmpty)
}

@Test(.timeLimit(.minutes(1))) func resourcesListReadAndRefuseUnknownLinks() async throws {
  let scratch = MCPScratch()
  let shot = try await scratch.addImage()
  let uri = "thought://" + shot.record.id
  let read = #"{"jsonrpc":"2.0","id":3,"method":"resources/read","params":{"uri":"\#(uri)"}}"#
  let transport = ScriptedTransport(lines: [
    initializeLine, initializedLine,
    #"{"jsonrpc":"2.0","id":2,"method":"resources/list"}"#, read,
    #"{"jsonrpc":"2.0","id":4,"method":"resources/read","params":{"uri":"thought://zzzzzzzz"}}"#,
    #"{"jsonrpc":"2.0","id":5,"method":"resources/list","params":{"cursor":"nonsense"}}"#,
  ])
  try await scratch.server.run(transport: transport)

  let sent = await transport.sent
  func answer(_ id: Int) throws -> [String: Value] {
    try #require(sent.first { $0["id"]?.intValue == id })
  }
  let listed = try answer(2)["result"]?.objectValue?["resources"]?.arrayValue
  #expect(listed?.compactMap { $0.objectValue?["uri"]?.stringValue } == [uri])
  let contents = try answer(3)["result"]?.objectValue?["contents"]?.arrayValue
  #expect(
    contents?.compactMap { $0.objectValue?["mimeType"]?.stringValue }
      == ["text/markdown", "image/jpeg"])
  #expect(try answer(4)["error"]?.objectValue?["code"]?.intValue == -32002)
  #expect(try answer(5)["error"]?.objectValue?["code"]?.intValue == -32602)
}

private actor Notices {
  private(set) var all: [ResourceWatch.Notice] = []

  func add(_ notice: ResourceWatch.Notice) {
    all.append(notice)
  }

  func wait(for notice: ResourceWatch.Notice) async throws {
    while !all.contains(notice) { try await Task.sleep(for: .milliseconds(20)) }
  }
}

@Test(.timeLimit(.minutes(1))) func aSessionHearsAboutNewThoughtsAndOnesItSubscribedTo()
  async throws
{
  let scratch = MCPScratch()
  let first = try record(await scratch.call("add_thought", ["text": "watched"]))
  let other = try record(await scratch.call("add_thought", ["text": "ignored"]))
  let watched = try #require(ThoughtID(rawValue: first.id))
  let ignored = try #require(ThoughtID(rawValue: other.id))
  let watch = ResourceWatch(environment: scratch.environment)
  let notices = Notices()
  let session = UUID()
  await watch.begin(session) { await notices.add($0) }
  await watch.subscribe(session, to: watched)

  for thought in [other, first] {
    await scratch.call(
      "edit_thought",
      ["id": .string(thought.id), "text": "changed", "version": .string(thought.version)])
  }
  try await notices.wait(for: .updated(watched))
  #expect(await !notices.all.contains(.updated(ignored)))
  #expect(await !notices.all.contains(.listChanged))

  await scratch.call("add_thought", ["text": "new"])
  try await notices.wait(for: .listChanged)
  await watch.end(session)
}

@Test func mcpAddAndListUseLabels() async throws {
  let scratch = MCPScratch()
  let added = try record(
    await scratch.call("add_thought", ["text": "x", "labels": ["agent", "AGENT"]]))
  #expect(added.labels == ["agent"])
  _ = try record(await scratch.call("add_thought", ["text": "y"]))
  let listed = try records(await scratch.call("list_thoughts", ["labels": ["AGENT", "other"]]))
  #expect(listed.map(\.id) == [added.id])
  #expect(listed.first?.labels == ["agent"])
  let bad = await scratch.call("add_thought", ["text": "z", "labels": ["a b"]])
  #expect(bad.isError == true)
  #expect(text(of: bad) == "a b: Label names can't have spaces")
  let wrong = await scratch.call("list_thoughts", ["labels": "agent"])
  #expect(wrong.isError == true)
}

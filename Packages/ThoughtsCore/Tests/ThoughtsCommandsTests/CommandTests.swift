import ArgumentParser
import Foundation
import ImageIO
import Synchronization
import Testing
import ThoughtsCore
import UniformTypeIdentifiers

@testable import ThoughtsCommands

private final class FakeRecognizer: TextRecognizing, Sendable {
  private let counter = Mutex(0)

  var calls: Int { counter.withLock { $0 } }

  func text(in image: URL) throws -> String {
    counter.withLock { $0 += 1 }
    return "invoice for the plumber"
  }
}

private final class Lines: Sendable {
  private let lines = Mutex<[String]>([])

  var all: [String] { lines.withLock { $0 } }
  var text: String { all.joined(separator: "\n") }

  func add(_ line: String) {
    lines.withLock { $0.append(line) }
  }

  func reset() {
    lines.withLock { $0 = [] }
  }
}

private final class Scratch {
  let root: URL
  let folder: URL
  let recognizer = FakeRecognizer()
  let out = Lines()
  let err = Lines()
  var stdin: String?

  init(folderPath: String? = nil) {
    root = FileManager.default.temporaryDirectory
      .appendingPathComponent("command-tests-\(UUID().uuidString)")
    folder = folderPath.map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("Thoughts")
    try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    if folderPath == nil {
      try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
  }

  deinit {
    try? FileManager.default.removeItem(at: root)
  }

  var location: StorageLocation {
    StorageLocation(environment: ["THOUGHTS_DIR": folder.path], home: root)
  }

  func environment(recognizer: Bool = true) -> CommandEnvironment {
    let stdin = stdin
    return CommandEnvironment(
      location: location,
      indexURL: location.indexURL,
      recognizer: recognizer ? self.recognizer : nil,
      stdin: { stdin },
      out: { [out] in out.add($0) },
      err: { [err] in err.add($0) },
      trash: { url in
        try FileManager.default.removeItem(at: url)
        return url
      }
    )
  }

  @discardableResult
  func run(_ arguments: String...) async -> Int32 {
    await run(arguments)
  }

  func run(_ arguments: [String]) async -> Int32 {
    do {
      let command = try ThoughtsCommand.parseAsRoot(arguments)
      guard let command = command as? any EnvironmentCommand else { return -1 }
      try await command.perform(in: environment())
      return 0
    } catch let code as ExitCode {
      return code.rawValue
    } catch {
      return ExitCode.validationFailure.rawValue
    }
  }

  func writePNG(named name: String = "shot.png") throws -> URL {
    let url = root.appendingPathComponent(name)
    let context = CGContext(
      data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    context.setFillColor(gray: 0.5, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(
      data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(destination))
    try (data as Data).write(to: url)
    return url
  }
}

private func decodeRecords(_ text: String) throws -> [ThoughtRecord] {
  let decoder = JSONDecoder()
  decoder.dateDecodingStrategy = .iso8601
  return try decoder.decode([ThoughtRecord].self, from: Data(text.utf8))
}

@Test func addThenListPrintsTheThought() async throws {
  let scratch = Scratch()
  #expect(await scratch.run("add", "buy", "oat milk") == 0)
  let id = try #require(scratch.out.all.first)
  #expect(id.count == 8)

  scratch.out.reset()
  #expect(await scratch.run("list") == 0)
  let line = try #require(scratch.out.all.first)
  #expect(scratch.out.all.count == 1)
  #expect(line.hasPrefix(id + "  "))
  #expect(line.hasSuffix("  buy oat milk"))
}

@Test func addReadsStdinWhenNoArguments() async throws {
  let scratch = Scratch()
  scratch.stdin = "first line\nsecond line\n"
  #expect(await scratch.run("add") == 0)
  scratch.out.reset()
  #expect(await scratch.run("list", "--json") == 0)
  let record = try #require(try decodeRecords(scratch.out.text).first)
  #expect(record.text == "first line\nsecond line")
  #expect(record.source?.app == "thoughts CLI")
}

@Test func listJSONDecodesToRecords() async throws {
  let scratch = Scratch()
  let image = try scratch.writePNG()
  await scratch.run("add", "plain text")
  await scratch.run("add", "--image", image.path, "--note", "the receipt")
  scratch.out.reset()
  #expect(await scratch.run("list", "--json") == 0)
  let records = try decodeRecords(scratch.out.text)
  #expect(records.count == 2)
  let text = try #require(records.first { $0.kind == "text" })
  #expect(text.text == "plain text")
  #expect(text.image == nil)
  let shot = try #require(records.first { $0.kind == "image" })
  #expect(shot.note == "the receipt")
  #expect(shot.text == nil)
  #expect(shot.source?.file == image.path)
  let imagePath = try #require(shot.image)
  #expect(FileManager.default.fileExists(atPath: imagePath))
  #expect(shot.file.hasSuffix(".md"))
}

@Test func doneHidesThoughtFromOpenList() async throws {
  let scratch = Scratch()
  await scratch.run("add", "finish taxes")
  let id = try #require(scratch.out.all.first)

  #expect(await scratch.run("done", id) == 0)
  scratch.out.reset()
  await scratch.run("list")
  #expect(scratch.out.all.isEmpty)
  await scratch.run("list", "--done")
  #expect(scratch.out.all.count == 1)

  #expect(await scratch.run("done", id, "--undo") == 0)
  scratch.out.reset()
  await scratch.run("list")
  #expect(scratch.out.all.count == 1)
  scratch.out.reset()
  await scratch.run("list", "--done")
  #expect(scratch.out.all.isEmpty)
}

@Test func pathPrintsImagePathForScreenshot() async throws {
  let scratch = Scratch()
  let image = try scratch.writePNG()
  await scratch.run("add", "--image", image.path)
  let id = try #require(scratch.out.all.first)
  await scratch.run("add", "a text thought")
  let textID = try #require(scratch.out.all.last)

  scratch.out.reset()
  #expect(await scratch.run("path", id) == 0)
  #expect(scratch.out.all.first?.hasSuffix(".png") == true)
  #expect(scratch.out.all.first?.hasPrefix(scratch.folder.path) == true)

  scratch.out.reset()
  #expect(await scratch.run("path", textID) == 0)
  #expect(scratch.out.all.first?.hasSuffix(".md") == true)
}

@Test func unknownIDExitsWithCodeOne() async throws {
  let scratch = Scratch()
  #expect(await scratch.run("show", "zzzzzzzz") == 1)
  #expect(await scratch.run("path", "zzzzzzzz") == 1)
  #expect(await scratch.run("done", "zzzzzzzz") == 1)
  #expect(scratch.err.all.count == 3)
  #expect(scratch.err.all.allSatisfy { !$0.contains("\n") })
}

@Test func unavailableFolderExitsWithCodeThree() async throws {
  let scratch = Scratch(folderPath: "/Volumes/thoughts-test-\(UUID().uuidString)/Thoughts")
  #expect(await scratch.run("list") == 3)
  #expect(await scratch.run("add", "hello") == 3)
  #expect(scratch.err.all.count == 2)
}

@Test func missingFolderFromSettingsExitsWithCodeThreeAndStaysMissing() async throws {
  let scratch = Scratch()
  let location = StorageLocation(environment: [:], home: scratch.root)
  let chosen = scratch.root.appendingPathComponent("Dropbox/Thoughts")
  try location.setFolder(chosen)
  let environment = CommandEnvironment(
    location: location, indexURL: location.indexURL, recognizer: nil, stdin: { nil },
    out: { _ in }, err: { [err = scratch.err] in err.add($0) })
  for arguments in [["list"], ["add", "hello"], ["path", "abcd"], ["done", "abcd"]] {
    let command = try #require(
      try ThoughtsCommand.parseAsRoot(arguments) as? any EnvironmentCommand)
    await #expect(throws: ExitCode(3)) { try await command.perform(in: environment) }
  }
  #expect(scratch.err.all.count == 4)
  #expect(!FileManager.default.fileExists(atPath: chosen.deletingLastPathComponent().path))
}

@Test func searchFindsRecognizedText() async throws {
  let scratch = Scratch()
  let image = try scratch.writePNG()
  await scratch.run("add", "--image", image.path)
  let id = try #require(scratch.out.all.first)
  await scratch.run("add", "something else")

  scratch.out.reset()
  #expect(await scratch.run("search", "plumber") == 0)
  #expect(scratch.out.all.count == 1)
  #expect(scratch.out.all.first?.hasPrefix(id) == true)
  #expect(scratch.recognizer.calls == 1)
}

@Test func listNeverCallsTheRecognizer() async throws {
  let scratch = Scratch()
  let image = try scratch.writePNG()
  await scratch.run("add", "--image", image.path)
  scratch.out.reset()
  #expect(await scratch.run("list") == 0)
  #expect(
    await scratch.run("show", try #require(scratch.out.all.first?.prefix(8)).description) == 0)
  #expect(scratch.recognizer.calls == 0)
}

@Test func usageErrorsExitWithTheUsageCode() async throws {
  let scratch = Scratch()
  let notImage = scratch.root.appendingPathComponent("notes.txt")
  try "words".write(to: notImage, atomically: true, encoding: .utf8)
  let usage = ExitCode.validationFailure.rawValue
  #expect(await scratch.run("add", "--image", notImage.path) == usage)
  #expect(await scratch.run("add") == usage)
  #expect(await scratch.run("add", "--note", "orphan", "text") == usage)
  #expect(await scratch.run("bogus") == usage)
}

@Test func exitCodesFollowTheErrorKind() {
  let id = ThoughtID(rawValue: "abcd1234")!
  #expect(exitCode(for: ThoughtsError.notFound("x")) == 1)
  #expect(exitCode(for: ThoughtsError.ambiguous("ab", [id])) == 1)
  #expect(exitCode(for: ThoughtsError.storageUnavailable("/Volumes/x")) == 3)
  #expect(exitCode(for: ThoughtsError.io("disk full")) == 4)
  #expect(exitCode(for: ThoughtsError.changedOnDisk(id)) == 4)
  #expect(exitCode(for: ThoughtsError.deletedOnDisk(id)) == 4)
  #expect(exitCode(for: ThoughtsError.folderNotEmpty(["a"])) == 4)
  #expect(exitCode(for: ThoughtsError.clipboardChanged) == 4)
  #expect(exitCode(for: ThoughtsError.noTrash("no Trash for a.md")) == 4)
  #expect(exitCode(for: CocoaError(.fileReadNoPermission)) == 4)
  #expect(errorMessage(for: ThoughtsError.io("one\ntwo")) == "one two")
  #expect(errorMessage(for: ThoughtsError.noTrash("no Trash for a.md")) == "no Trash for a.md")
}

@Test func stdinThatCantBeReadThrowsInsteadOfCrashing() throws {
  let scratch = Scratch()
  let notes = scratch.root.appendingPathComponent("notes.txt")
  try Data("piped text\n".utf8).write(to: notes)
  let empty = scratch.root.appendingPathComponent("empty.txt")
  try Data().write(to: empty)
  #expect(try CommandEnvironment.input(from: FileHandle(forReadingFrom: notes)) == "piped text\n")
  #expect(try CommandEnvironment.input(from: FileHandle(forReadingFrom: empty)) == "")
  let descriptor = open(scratch.folder.path, O_RDONLY)
  try #require(descriptor >= 0)
  let folder = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  #expect(throws: (any Error).self) { try CommandEnvironment.input(from: folder) }
}

@Test func addExitsWithCodeFourWhenStdinCantBeRead() async throws {
  let scratch = Scratch()
  let base = scratch.environment()
  let environment = CommandEnvironment(
    location: base.location, indexURL: base.indexURL, recognizer: nil,
    stdin: { throw CocoaError(.fileReadUnknown) }, out: base.out, err: base.err)
  let command = try #require(try ThoughtsCommand.parseAsRoot(["add"]) as? any EnvironmentCommand)
  await #expect(throws: ExitCode(4)) { try await command.perform(in: environment) }
  #expect(scratch.err.all.count == 1)
  #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.folder.path).isEmpty)
}

@Test func versionComesFromTheEnclosingAppBundle() throws {
  let scratch = Scratch()
  let helpers = scratch.root.appendingPathComponent("Thoughts.app/Contents/Helpers")
  try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
  let plist = ["CFBundleName": "Thoughts", "CFBundleShortVersionString": "1.2.3"]
  try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    .write(to: helpers.deletingLastPathComponent().appendingPathComponent("Info.plist"))
  let tool = helpers.appendingPathComponent("thoughts")
  try Data().write(to: tool)
  let link = scratch.root.appendingPathComponent("linked-thoughts")
  try FileManager.default.createSymbolicLink(at: link, withDestinationURL: tool)

  #expect(CommandEnvironment.appVersion(forExecutable: tool) == "1.2.3")
  #expect(CommandEnvironment.appVersion(forExecutable: link) == "1.2.3")
  let loose = scratch.root.appendingPathComponent("loose")
  try Data().write(to: loose)
  #expect(CommandEnvironment.appVersion(forExecutable: loose) == "dev")
  #expect(ThoughtsCommand.configuration.version == "dev")
}

@Test func bundleNameFollowsSymlinkedExecutable() throws {
  let scratch = Scratch()
  let helpers = scratch.root.appendingPathComponent("Dev.app/Contents/Helpers")
  try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
  let plist = ["CFBundleName": "Thoughts Dev"]
  try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    .write(to: helpers.deletingLastPathComponent().appendingPathComponent("Info.plist"))
  let tool = helpers.appendingPathComponent("thoughts")
  try Data().write(to: tool)
  let bin = scratch.root.appendingPathComponent("bin")
  try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
  let link = bin.appendingPathComponent("thoughts")
  try FileManager.default.createSymbolicLink(at: link, withDestinationURL: tool)

  #expect(CommandEnvironment.appName(forExecutable: tool) == "Thoughts Dev")
  #expect(CommandEnvironment.appName(forExecutable: link) == "Thoughts Dev")
  let loose = scratch.root.appendingPathComponent("loose")
  try Data().write(to: loose)
  #expect(CommandEnvironment.appName(forExecutable: loose) == "Thoughts")
}

@Test func limitKeepsTheNewestAndPrintsThemOldestFirst() async throws {
  let scratch = Scratch()
  for name in ["one", "two", "three"] {
    await scratch.run("add", name)
    try await Task.sleep(for: .milliseconds(5))
  }
  scratch.out.reset()
  #expect(await scratch.run("list", "--limit", "2", "--json") == 0)
  #expect(try decodeRecords(scratch.out.text).map(\.text) == ["two", "three"])
  scratch.out.reset()
  #expect(await scratch.run("list", "--before", "2026-01-01") == 0)
  #expect(scratch.out.all.isEmpty)
  #expect(await scratch.run("list", "--limit", "0") == ExitCode.validationFailure.rawValue)
  #expect(await scratch.run("list", "--since", "soon") == ExitCode.validationFailure.rawValue)
}

@Test func editAndDeleteCommandsChangeTheFiles() async throws {
  let scratch = Scratch()
  await scratch.run("add", "buy milk")
  let id = try #require(scratch.out.all.first)
  #expect(await scratch.run("edit", id, "--text", "buy oat milk") == 0)
  scratch.out.reset()
  await scratch.run("list", "--json")
  #expect(try decodeRecords(scratch.out.text).map(\.text) == ["buy oat milk"])
  #expect(await scratch.run("delete", String(id.prefix(5))) == 1)
  #expect(await scratch.run("delete", id) == 0)
  #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.folder.path).isEmpty)
}

@Test func recordCarriesLabels() throws {
  let folder = FileManager.default.temporaryDirectory
    .appendingPathComponent("record-labels-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = ThoughtStore(folder: folder, trash: { $0 })
  let tagged = try store.add(NewThought(content: .text("x"), tags: ["agent"]))
  let plain = try store.add(NewThought(content: .text("y")))
  func labels(of thought: Thought) throws -> [String]? {
    let data = try JSONEncoder().encode(ThoughtRecord(thought, store: store))
    let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    return object?["labels"] as? [String]
  }
  #expect(try labels(of: tagged) == ["agent"])
  #expect(try labels(of: plain) == [])
}

@Test func addTakesLabelsInExistingCasing() async throws {
  let scratch = Scratch()
  _ = try ThoughtStore(folder: scratch.folder).add(
    NewThought(content: .text("seed"), tags: ["Agent"]))
  #expect(
    await scratch.run(
      "add", "x", "--label", "agent", "--label", "AGENT", "--label", "work", "--json")
      == 0)
  let added = try #require(try decodeRecords("[" + scratch.out.text + "]").first)
  #expect(added.labels == ["Agent", "work"])
}

@Test func addRejectsBadLabelBeforeWriting() async throws {
  let scratch = Scratch()
  #expect(await scratch.run("add", "x", "--label", "a b") == ExitCode.validationFailure.rawValue)
  #expect(scratch.err.all == ["a b: Label names can't have spaces"])
  #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.folder.path).isEmpty)
}

@Test func listFiltersByLabel() async throws {
  let scratch = Scratch()
  let store = ThoughtStore(folder: scratch.folder)
  _ = try store.add(NewThought(content: .text("a"), tags: ["Agent"]))
  _ = try store.add(NewThought(content: .text("b"), tags: ["work"]))
  let done = try store.add(NewThought(content: .text("c"), tags: ["agent"]))
  _ = try store.add(NewThought(content: .text("d")))
  _ = try store.setDone(true, for: done, at: Date())
  await scratch.run("list", "--label", "agent", "--label", "WORK", "--json")
  let open = try decodeRecords(scratch.out.text).map(\.text)
  #expect(Set(open) == ["a", "b"])
  scratch.out.reset()
  await scratch.run("list", "--label", "agent", "--all", "--json")
  #expect(Set(try decodeRecords(scratch.out.text).map(\.text)) == ["a", "c"])
}

@Test func addTakesCasingFromSavedLabelsWithoutWritingSettings() async throws {
  let scratch = Scratch()
  try LabelCatalog(location: scratch.location).setOrder(["Agent"], for: scratch.folder)
  let before = try Data(contentsOf: scratch.location.settingsFile)
  #expect(await scratch.run("add", "x", "--label", "agent", "--json") == 0)
  let added = try #require(try decodeRecords("[" + scratch.out.text + "]").first)
  #expect(added.labels == ["Agent"])
  #expect(try Data(contentsOf: scratch.location.settingsFile) == before)
}

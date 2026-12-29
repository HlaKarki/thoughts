import AppKit
import Foundation
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct AgentSetupTests {
  struct Config: Decodable, Equatable {
    var name: String?
    let command: String
    let args: [String]
  }

  struct Refused: Error {}

  static let spaced = URL(
    fileURLWithPath: "/Applications/Thoughts Dev.app/Contents/Helpers/thoughts")

  static func setup(_ agent: Agent, in setups: [AgentSetup]) throws -> AgentSetup {
    try #require(setups.first { $0.agent == agent })
  }

  static func text(_ setup: AgentSetup) throws -> String {
    guard case .copy(let text) = setup.action else {
      Issue.record("Expected a copy action")
      return ""
    }
    return text
  }

  static func link(_ setup: AgentSetup) throws -> URL {
    guard case .open(let url) = setup.action else {
      Issue.record("Expected an open action")
      return URL(fileURLWithPath: "/")
    }
    return url
  }

  static func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("thoughts.tests.bin.\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  @Test func shellCommandsQuoteAHelperPathWithASpace() throws {
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts", version: "1.4.0")
    let helper = "'/Applications/Thoughts Dev.app/Contents/Helpers/thoughts'"
    #expect(
      try Self.text(Self.setup(.claudeCode, in: setups))
        == "claude mcp add --scope user thoughts -- \(helper) mcp")
    #expect(
      try Self.text(Self.setup(.codex, in: setups)) == "codex mcp add thoughts -- \(helper) mcp")
    #expect(
      try Self.text(Self.setup(.openCode, in: setups))
        == "opencode mcp add --global thoughts -- \(helper) mcp")
  }

  @Test func theCatalogListsEveryAgentWithOtherAppsLast() throws {
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts", version: "1.4.0")
    #expect(
      setups.map(\.agent) == [
        .claudeCode, .codex, .claudeDesktop, .cursor, .vsCode, .lmStudio, .zed, .openCode,
        .claudeDuet, .other,
      ])
    #expect(try Self.setup(.claudeDuet, in: setups).action == .folder)
  }

  @Test func theInstallLinksCarryTheSameCommandAndArgs() throws {
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts", version: "1.4.0")
    let expected = Config(name: nil, command: Self.spaced.path, args: ["mcp"])

    let cursor = try Self.link(Self.setup(.cursor, in: setups))
    let parts = try #require(URLComponents(url: cursor, resolvingAgainstBaseURL: false))
    #expect(cursor.scheme == "cursor")
    #expect(parts.host == "anysphere.cursor-deeplink")
    #expect(parts.path == "/mcp/install")
    #expect(parts.queryItems?.first { $0.name == "name" }?.value == "thoughts")
    let encoded = try #require(parts.queryItems?.first { $0.name == "config" }?.value)
    let decoded = try JSONDecoder().decode(
      Config.self, from: try #require(Data(base64Encoded: encoded)))
    #expect(decoded == expected)

    let vsCode = try Self.link(Self.setup(.vsCode, in: setups)).absoluteString
    let prefix = "vscode:mcp/install?"
    #expect(vsCode.hasPrefix(prefix))
    let payload = try #require(String(vsCode.dropFirst(prefix.count)).removingPercentEncoding)
    let config = try JSONDecoder().decode(Config.self, from: Data(payload.utf8))
    #expect(config == Config(name: "thoughts", command: Self.spaced.path, args: ["mcp"]))

    let lmStudio = try Self.link(Self.setup(.lmStudio, in: setups))
    let studio = try #require(URLComponents(url: lmStudio, resolvingAgainstBaseURL: false))
    #expect(lmStudio.scheme == "lmstudio")
    #expect(studio.host == "add_mcp")
    #expect(studio.queryItems?.first { $0.name == "name" }?.value == "thoughts")
    let studioConfig = try #require(studio.queryItems?.first { $0.name == "config" }?.value)
    let studioDecoded = try JSONDecoder().decode(
      Config.self, from: try #require(Data(base64Encoded: studioConfig)))
    #expect(studioDecoded == expected)
  }

  struct Manifest: Decodable {
    struct Author: Decodable { let name: String }
    struct MCPConfig: Decodable {
      let command: String
      let args: [String]
    }
    struct Server: Decodable {
      let type: String
      let entryPoint: String
      let mcpConfig: MCPConfig
    }
    let manifestVersion: String
    let name: String
    let displayName: String
    let version: String
    let description: String
    let author: Author
    let server: Server
  }

  static func unzip(_ archive: Data, _ arguments: String...) throws -> (Int32, Data) {
    let folder = try Self.folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("bundle.mcpb")
    try archive.write(to: file)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    process.arguments = arguments + [file.path]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, data)
  }

  static func manifest(_ archive: Data) throws -> Manifest {
    let (status, listing) = try Self.unzip(archive, "-Z1")
    #expect(status == 0)
    #expect(String(decoding: listing, as: UTF8.self) == "manifest.json\n")
    #expect(try Self.unzip(archive, "-tq").0 == 0)
    let (read, json) = try Self.unzip(archive, "-p")
    #expect(read == 0)
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(Manifest.self, from: json)
  }

  @Test func theClaudeDesktopBundleIsAZipWhoseManifestRunsTheInstalledHelper() throws {
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts", version: "1.4.0")
    guard case .install(let bundle) = try Self.setup(.claudeDesktop, in: setups).action else {
      Issue.record("Expected an install action")
      return
    }
    #expect(bundle.fileName == "thoughts.mcpb")
    let manifest = try Self.manifest(bundle.archive)
    #expect(manifest.manifestVersion == "0.3")
    #expect(manifest.name == "thoughts")
    #expect(manifest.displayName == "Thoughts")
    #expect(manifest.version == "1.4.0")
    #expect(manifest.description == "List, add, search, edit and delete your thoughts.")
    #expect(manifest.author.name == "Hla Htun")
    #expect(manifest.server.type == "binary")
    #expect(manifest.server.entryPoint == Self.spaced.path)
    #expect(manifest.server.mcpConfig.command == Self.spaced.path)
    #expect(manifest.server.mcpConfig.args == ["mcp"])

    let debug = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts-dev", version: "1.5.0")
    guard case .install(let dev) = try Self.setup(.claudeDesktop, in: debug).action else {
      Issue.record("Expected an install action")
      return
    }
    #expect(dev.fileName == "thoughts-dev.mcpb")
    let devManifest = try Self.manifest(dev.archive)
    #expect(devManifest.name == "thoughts-dev")
    #expect(devManifest.displayName == "Thoughts Dev")
  }

  @Test func theOtherAppsJSONIsValidAndNamesTheServer() throws {
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts", version: "1.4.0")
    let text = try Self.text(Self.setup(.other, in: setups))
    struct Wrapper: Decodable { let mcpServers: [String: Config] }
    let wrapper = try JSONDecoder().decode(Wrapper.self, from: Data(text.utf8))
    #expect(wrapper.mcpServers["thoughts"]?.command == Self.spaced.path)

    let zed = try Self.text(Self.setup(.zed, in: setups))
    struct Zed: Decodable {
      enum CodingKeys: String, CodingKey { case servers = "context_servers" }
      let servers: [String: Config]
    }
    let servers = try JSONDecoder().decode(Zed.self, from: Data(zed.utf8)).servers
    #expect(servers["thoughts"] == Config(name: nil, command: Self.spaced.path, args: ["mcp"]))
  }

  @Test func theDebugBuildNamesItsServerAndCommandThoughtsDev() throws {
    #expect(AgentSetup.serverName(bundleIdentifier: "dev.hla.thoughts.debug") == "thoughts-dev")
    #expect(AgentSetup.serverName(bundleIdentifier: "dev.hla.thoughts") == "thoughts")
    let setups = AgentSetup.setups(
      helper: Self.spaced, serverName: "thoughts-dev", version: "1.4.0")
    #expect(
      try Self.text(Self.setup(.claudeCode, in: setups)).hasPrefix(
        "claude mcp add --scope user thoughts-dev "))
    let command = CommandLineLink.command(helper: Self.spaced, commandName: "thoughts-dev")
    #expect(command.hasSuffix("/usr/local/bin/thoughts-dev'"))
  }

  @Test func theCommandLineStateFollowsPathOrder() throws {
    let first = try Self.folder()
    let second = try Self.folder()
    defer {
      try? FileManager.default.removeItem(at: first)
      try? FileManager.default.removeItem(at: second)
    }
    let helper = first.appendingPathComponent("Helper")
    try Data().write(to: helper)
    let elsewhere = first.appendingPathComponent("Elsewhere")
    try Data().write(to: elsewhere)
    func state(_ folders: [URL], install: URL = second) -> CommandLineState {
      CommandLineLink.state(
        helper: helper, commandName: "thoughts", searchFolders: folders, installFolder: install)
    }
    #expect(state([first, second]) == .missing)

    let firstLink = first.appendingPathComponent("thoughts")
    let secondLink = second.appendingPathComponent("thoughts")
    try FileManager.default.createSymbolicLink(at: firstLink, withDestinationURL: elsewhere)
    try FileManager.default.createSymbolicLink(at: secondLink, withDestinationURL: helper)
    #expect(state([first, second]) == .other(firstLink, replaceable: false))
    #expect(!state([first, second]).canReplace)
    #expect(state([second, first]) == .ready)
    #expect(state([first, second], install: first) == .other(firstLink, replaceable: true))

    try FileManager.default.removeItem(at: firstLink)
    try Data().write(to: firstLink)
    #expect(state([first, second], install: first) == .other(firstLink, replaceable: false))
  }

  @Test func aDanglingLinkInTheInstallFolderCanBeReplaced() throws {
    let bin = try Self.folder()
    defer { try? FileManager.default.removeItem(at: bin) }
    let link = bin.appendingPathComponent("thoughts")
    try FileManager.default.createSymbolicLink(
      at: link, withDestinationURL: bin.appendingPathComponent("Gone"))
    let state = CommandLineLink.state(
      helper: Self.spaced, commandName: "thoughts", searchFolders: [bin], installFolder: bin)
    #expect(state == .other(link, replaceable: true))
    #expect(state.canReplace)
  }

  @Test func quotingEscapesAnApostrophe() {
    let helper = URL(fileURLWithPath: "/tmp/O'Brien/Thoughts.app/Contents/Helpers/thoughts")
    let setups = AgentSetup.setups(helper: helper, serverName: "thoughts", version: "1.4.0")
    #expect(
      setups.first.flatMap { try? Self.text($0) }
        == "claude mcp add --scope user thoughts -- '/tmp/O'\\''Brien/Thoughts.app/Contents/Helpers/thoughts' mcp"
    )
  }

  @Test func theAdminScriptEscapesBackslashesAndQuotes() {
    #expect(
      AdminShell.script(for: #"echo "a\b""#)
        == #"do shell script "echo \"a\\b\"" with administrator privileges"#)
  }

  @Test func anAppTranslocationPathIsDetected() throws {
    let moved = URL(
      fileURLWithPath: "/private/var/folders/ab/cd/T/AppTranslocation/1234-5678/d/Thoughts.app")
    #expect(AgentSetup.isTranslocated(moved))
    #expect(!AgentSetup.isTranslocated(URL(fileURLWithPath: "/Applications/Thoughts.app")))
    let system = FakeSystem()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences(), bundle: moved)
    #expect(model.isTranslocated)
    #expect(model.setups.isEmpty)
  }

  @Test func openingSettingsAgainKeepsAFailedInstallForTheAlert() async throws {
    let bin = try Self.folder()
    defer { try? FileManager.default.removeItem(at: bin) }
    let shell = AdminShell { _ in throw AdminShell.Failed(message: "Permission denied") }
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences(), adminShell: shell,
      searchFolders: [bin])
    await model.installCommandLine()
    model.refresh()
    #expect(model.failures.map(\.message) == ["Permission denied"])
  }

  @Test func installingTheCommandLineHandlesCancelFailureAndSuccess() async throws {
    let bin = try Self.folder()
    defer { try? FileManager.default.removeItem(at: bin) }
    let helper = bin.appendingPathComponent("Helper")
    try Data().write(to: helper)
    let log = CallLog()
    let outcome = Outcome()
    let shell = AdminShell { command in
      log.add(command)
      try outcome.next(link: bin.appendingPathComponent("thoughts"), helper: helper)
    }
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences(), adminShell: shell,
      helper: helper, searchFolders: [bin])
    #expect(model.commandLine == .missing)

    outcome.queue = [AdminShell.Cancelled()]
    await model.installCommandLine()
    #expect(model.failures.isEmpty)
    #expect(model.commandLine == .missing)

    outcome.queue = [AdminShell.Failed(message: "Permission denied")]
    await model.installCommandLine()
    #expect(model.failures.map(\.message) == ["Permission denied"])
    #expect(model.commandLine == .missing)

    outcome.queue = [nil]
    await model.installCommandLine()
    #expect(model.failures.isEmpty)
    #expect(model.commandLine == .ready)
    #expect(log.events.count == 3)
    #expect(log.events[2].hasPrefix("mkdir -p '/usr/local/bin' && ln -sfn '"))
  }

  @Test func copyingASetupWritesTheBoardAndMarksTheChangeAsOurs() throws {
    let board = Throwaway.pasteboard()
    let writer = PasteboardWriter(pasteboard: board)
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences(), pasteboard: writer)
    let setup = try Self.setup(.claudeCode, in: model.setups)
    model.copySetup(setup)
    #expect(board.string(forType: .string) == (try Self.text(setup)))
    #expect(writer.ownChangeCounts.contains(board.changeCount))
    #expect(model.copied == .claudeCode)
  }

  static func app(_ version: String?) throws -> URL {
    let app = try Self.folder().appendingPathComponent("LM Studio.app", isDirectory: true)
    let contents = app.appendingPathComponent("Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    var info: [String: Any] = ["CFBundleIdentifier": "ai.elementlabs.lmstudio"]
    if let version { info["CFBundleShortVersionString"] = version }
    let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    try data.write(to: contents.appendingPathComponent("Info.plist"))
    return app
  }

  @Test func versionsCompareNumberByNumber() {
    #expect(AppVersion.isBefore("0.3.2", "0.3.17"))
    #expect(AppVersion.isBefore("0.3.9", "0.3.17"))
    #expect(AppVersion.isBefore("0.3.16-beta.2", "0.3.17"))
    #expect(!AppVersion.isBefore("0.3.17", "0.3.17"))
    #expect(!AppVersion.isBefore("0.4", "0.3.17"))
    #expect(!AppVersion.isBefore("1.0.0-beta", "0.3.17"))
    #expect(!AppVersion.isBefore("", "0.3.17"))
  }

  @Test func rowsForMissingAppsMoveBelowTheRestWithOtherAppsLast() throws {
    let system = FakeSystem()
    system.missingApps = ["dev.zed.Zed", "com.anthropic.claudefordesktop"]
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    #expect(model.missing == [.zed, .claudeDesktop])
    #expect(
      model.setups.map(\.agent) == [
        .claudeCode, .codex, .cursor, .vsCode, .lmStudio, .openCode, .claudeDuet,
        .claudeDesktop, .zed, .other,
      ])

    system.missingApps = []
    system.handles = false
    model.refresh()
    #expect(model.missing == [.cursor, .vsCode, .lmStudio])
    #expect(model.setups.map(\.agent).suffix(4) == [.cursor, .vsCode, .lmStudio, .other])
  }

  @Test func anLMStudioOlderThanItsInstallLinkIsOutdated() throws {
    let system = FakeSystem()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    #expect(model.outdated.isEmpty)
    let cases: [(String?, Bool)] = [
      ("0.3.2", true), ("0.3.17", false), ("0.4.1", false), (nil, false),
    ]
    for (version, outdated) in cases {
      let app = try Self.app(version)
      defer { try? FileManager.default.removeItem(at: app.deletingLastPathComponent()) }
      system.appLocations["ai.elementlabs.lmstudio"] = app
      model.refresh()
      #expect(model.outdated.contains(.lmStudio) == outdated, "\(version ?? "no version")")
      #expect(!model.missing.contains(.lmStudio))
    }
  }

  @Test func addToClaudeWritesTheBundleAndOpensItInClaude() async throws {
    let folder = try Self.folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let bundles = folder.appendingPathComponent("Thoughts", isDirectory: true)
    let claude = URL(fileURLWithPath: "/Applications/Claude.app")
    let system = FakeSystem()
    system.appLocations["com.anthropic.claudefordesktop"] = claude
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences(), bundleFolder: bundles)
    let setup = try Self.setup(.claudeDesktop, in: model.setups)

    await model.installSetup(setup)
    let file = bundles.appendingPathComponent("thoughts.mcpb")
    #expect(system.openedFiles.map(\.file.path) == [file.path])
    #expect(system.openedFiles.map(\.app) == [claude])
    #expect(model.openFailed == nil)
    let manifest = try Self.manifest(Data(contentsOf: file))
    #expect(manifest.server.entryPoint == SettingsFixtures.helper.path)

    system.opens = false
    await model.installSetup(setup)
    #expect(model.openFailed == .claudeDesktop)

    system.opens = true
    model.refresh()
    #expect(model.openFailed == nil)
    try FileManager.default.removeItem(at: bundles)
    try Data().write(to: bundles)
    await model.installSetup(setup)
    #expect(model.openFailed == .claudeDesktop)
    #expect(system.openedFiles.count == 2)
  }

  @Test func theClaudeDuetRowCopiesTheFolderPathAndWarnsInsideLibrary() throws {
    let board = Throwaway.pasteboard()
    let writer = PasteboardWriter(pasteboard: board)
    let pictures = SettingsFixtures.home.appendingPathComponent(
      "Pictures/Thoughts", isDirectory: true)
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences(),
      mover: SettingsFixtures.mover(folder: pictures), pasteboard: writer)
    model.copyStoragePath()
    #expect(board.string(forType: .string) == pictures.path)
    #expect(writer.ownChangeCounts.contains(board.changeCount))
    #expect(model.copied == .claudeDuet)
    #expect(!model.folderIsOutOfDuetReach)

    let cases = [
      ("Library/Mobile Documents/com~apple~CloudDocs/Thoughts", true), ("Library", true),
      ("LibraryNotes/Thoughts", false),
    ]
    for (path, outside) in cases {
      let folder = SettingsFixtures.home.appendingPathComponent(path, isDirectory: true)
      let moved = try SettingsFixtures.settings(
        system: FakeSystem(), preferences: SettingsFixtures.preferences(),
        mover: SettingsFixtures.mover(folder: folder))
      #expect(moved.folderIsOutOfDuetReach == outside, "\(path)")
    }
  }

  @Test func aLinkThatFailsToOpenNamesTheApp() throws {
    let system = FakeSystem()
    system.opens = false
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    model.openSetup(try Self.setup(.cursor, in: model.setups))
    #expect(model.openFailed == .cursor)
  }
}

final class Outcome: @unchecked Sendable {
  private let lock = NSLock()
  private var pending: [(any Error)?] = []

  var queue: [(any Error)?] {
    get { lock.withLock { pending } }
    set { lock.withLock { pending = newValue } }
  }

  func next(link: URL, helper: URL) throws {
    let result = lock.withLock { pending.isEmpty ? nil : pending.removeFirst() }
    if let result { throw result }
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: helper)
  }
}

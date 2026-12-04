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
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts")
    let helper = "'/Applications/Thoughts Dev.app/Contents/Helpers/thoughts'"
    #expect(
      try Self.text(Self.setup(.claudeCode, in: setups))
        == "claude mcp add thoughts -- \(helper) mcp")
    #expect(
      try Self.text(Self.setup(.codex, in: setups)) == "codex mcp add thoughts -- \(helper) mcp")
  }

  @Test func theInstallLinksCarryTheSameCommandAndArgs() throws {
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts")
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
  }

  @Test func theOtherAppsJSONIsValidAndNamesTheServer() throws {
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts")
    let text = try Self.text(Self.setup(.other, in: setups))
    struct Wrapper: Decodable { let mcpServers: [String: Config] }
    let wrapper = try JSONDecoder().decode(Wrapper.self, from: Data(text.utf8))
    #expect(wrapper.mcpServers["thoughts"]?.command == Self.spaced.path)
  }

  @Test func theDebugBuildNamesItsServerAndCommandThoughtsDev() throws {
    #expect(AgentSetup.serverName(bundleIdentifier: "dev.hla.thoughts.debug") == "thoughts-dev")
    #expect(AgentSetup.serverName(bundleIdentifier: "dev.hla.thoughts") == "thoughts")
    let setups = AgentSetup.setups(helper: Self.spaced, serverName: "thoughts-dev")
    #expect(
      try Self.text(Self.setup(.claudeCode, in: setups)).hasPrefix("claude mcp add thoughts-dev "))
    let command = CommandLineLink.command(helper: Self.spaced, commandName: "thoughts-dev")
    #expect(command.hasSuffix("/usr/local/bin/thoughts-dev'"))
  }

  @Test func theCommandLineStateReadsLinksInTheSearchFolders() throws {
    let usr = try Self.folder()
    let brew = try Self.folder()
    defer {
      try? FileManager.default.removeItem(at: usr)
      try? FileManager.default.removeItem(at: brew)
    }
    let helper = usr.appendingPathComponent("Helper")
    try Data().write(to: helper)
    let elsewhere = usr.appendingPathComponent("Elsewhere")
    try Data().write(to: elsewhere)
    let folders = [usr, brew]
    func state() -> CommandLineState {
      CommandLineLink.state(helper: helper, commandName: "thoughts", searchFolders: folders)
    }
    #expect(state() == .missing)

    let usrLink = usr.appendingPathComponent("thoughts")
    try FileManager.default.createSymbolicLink(at: usrLink, withDestinationURL: elsewhere)
    #expect(state() == .other(usrLink))
    #expect(state().canReplace)
    try FileManager.default.removeItem(at: usrLink)

    try Data().write(to: usrLink)
    #expect(state() == .other(usrLink))
    #expect(!state().canReplace)
    try FileManager.default.removeItem(at: usrLink)

    try FileManager.default.createSymbolicLink(
      at: brew.appendingPathComponent("thoughts"), withDestinationURL: helper)
    #expect(state() == .ready)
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
    #expect(model.commandLineError == nil)
    #expect(model.commandLine == .missing)

    outcome.queue = [AdminShell.Failed(message: "Permission denied")]
    await model.installCommandLine()
    #expect(model.commandLineError == "Permission denied")
    #expect(model.commandLine == .missing)

    outcome.queue = [nil]
    await model.installCommandLine()
    #expect(model.commandLineError == nil)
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

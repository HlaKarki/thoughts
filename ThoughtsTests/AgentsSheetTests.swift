import AppKit
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct AgentsSheetTests {
  struct Row: CustomTestStringConvertible {
    let testDescription: String
    let agent: Agent
    var isMissing = false
    var isOutdated = false
    var openFailed = false
    var isOutOfReach = false
    let shows: AgentRowContent
  }

  nonisolated static let rows = [
    Row(
      testDescription: "a missing app has no button", agent: .cursor, isMissing: true,
      shows: AgentRowContent(status: .plain("Not installed"))),
    Row(
      testDescription: "Zed keeps its button, because Zed Preview counts as missing", agent: .zed,
      isMissing: true,
      shows: AgentRowContent(status: .plain("Not installed"), button: "Copy JSON")),
    Row(
      testDescription: "a missing Claude Duet has no button, wherever the folder is",
      agent: .claudeDuet, isMissing: true, isOutOfReach: true,
      shows: AgentRowContent(status: .plain("Not installed"))),
    Row(
      testDescription: "an app removed after a failed open is only missing", agent: .claudeDesktop,
      isMissing: true, openFailed: true,
      shows: AgentRowContent(status: .plain("Not installed"))),
    Row(
      testDescription: "an old LM Studio says which version it needs", agent: .lmStudio,
      isOutdated: true, openFailed: true,
      shows: AgentRowContent(status: .plain("Needs LM Studio 0.3.17 or later"))),
    Row(
      testDescription: "a failed open replaces the line under Claude Desktop",
      agent: .claudeDesktop, openFailed: true,
      shows: AgentRowContent(note: .warning("Couldn't open"), button: "Add to Claude")),
    Row(
      testDescription: "a failed open stands beside any other button", agent: .cursor,
      openFailed: true,
      shows: AgentRowContent(status: .warning("Couldn't open"), button: "Add to Cursor")),
    Row(
      testDescription: "Claude Duet has no button for a folder it can't reach", agent: .claudeDuet,
      isOutOfReach: true,
      shows: AgentRowContent(
        note: .warning("Can't reach iCloud Drive or Library. Move it in Storage."))),
    Row(
      testDescription: "Claude Desktop is ready", agent: .claudeDesktop,
      shows: AgentRowContent(
        note: .help("Claude warns about every extension file."), button: "Add to Claude")),
    Row(
      testDescription: "Claude Code is ready", agent: .claudeCode,
      shows: AgentRowContent(button: "Copy command")),
    Row(
      testDescription: "Claude Duet is ready", agent: .claudeDuet,
      shows: AgentRowContent(button: "Copy path")),
  ]

  @Test(arguments: rows)
  func aRowSaysWhatIsWrongAndKeepsOnlyAButtonThatWorks(_ row: Row) throws {
    let setups = AgentSetup.setups(
      helper: SettingsFixtures.helper, serverName: "thoughts", version: "1.4.0")
    let content = AgentRowContent(
      setup: try AgentSetupTests.setup(row.agent, in: setups), isMissing: row.isMissing,
      isOutdated: row.isOutdated, openFailed: row.openFailed, isOutOfReach: row.isOutOfReach)
    #expect(content == row.shows)
  }

  private func sheet(_ model: SettingsModel) -> NSView {
    VoiceOver.host(AgentsSheet(model: model), width: 440)
  }

  @Test func theSheetListsEveryAppAndItsCopyButtonsNameTheApp() throws {
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences())
    #expect(VoiceOver.headings(shownBy: sheet(model)) == ["Connect an agent"])
    #expect(
      VoiceOver.names(shownBy: sheet(model)) == [
        "Connect an agent", "Agents can list, add, search, edit and delete your thoughts.",
        "Claude Code", "Copy command for Claude Code",
        "Codex", "Copy command for Codex",
        "Claude Desktop, Claude warns about every extension file.", "Add to Claude",
        "Cursor", "Add to Cursor",
        "VS Code", "Add to VS Code",
        "LM Studio", "Add to LM Studio",
        "Zed", "Copy JSON for Zed",
        "OpenCode", "Copy command for OpenCode",
        "Claude Duet", "Copy path for Claude Duet",
        "Other apps", "Copy JSON for Other apps",
        "Done",
      ])
  }

  @Test func tabStopsOnlyAtTheButtonsYouCanSee() throws {
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences())
    let host = NSHostingView(rootView: AgentsSheet(model: model))
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 440, height: 640), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    window.recalculateKeyViewLoop()
    var chain: [NSView] = [host]
    while let next = chain.last?.nextKeyView, !chain.contains(where: { $0 === next }) {
      chain.append(next)
    }
    let tenAppsAndDone = 11
    #expect(chain.count - 1 == tenAppsAndDone)
  }

  @Test func theSheetSaysWhatIsWrongWithEachApp() throws {
    let lmStudio = try AgentSetupTests.app("0.3.2")
    defer { try? FileManager.default.removeItem(at: lmStudio.deletingLastPathComponent()) }
    let system = FakeSystem()
    system.missingApps = ["com.anthropic.claudefordesktop", "dev.zed.Zed"]
    system.appLocations["ai.elementlabs.lmstudio"] = lmStudio
    system.opens = false
    let library = SettingsFixtures.home.appendingPathComponent("Library/Thoughts")
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences(),
      mover: SettingsFixtures.mover(folder: library))
    model.openSetup(try AgentSetupTests.setup(.cursor, in: model.setups))
    #expect(
      VoiceOver.names(shownBy: sheet(model)).dropFirst(2) == [
        "Claude Code", "Copy command for Claude Code",
        "Codex", "Copy command for Codex",
        "Cursor", "Couldn't open", "Add to Cursor",
        "VS Code", "Add to VS Code",
        "LM Studio", "Needs LM Studio 0.3.17 or later",
        "OpenCode", "Copy command for OpenCode",
        "Claude Duet, Can't reach iCloud Drive or Library. Move it in Storage.",
        "Claude Desktop", "Not installed",
        "Zed", "Not installed", "Copy JSON for Zed",
        "Other apps", "Copy JSON for Other apps",
        "Done",
      ])
  }

  @Test func anAppThatGoesMissingKeepsItsPlaceWhileTheSheetIsOpen() throws {
    let system = FakeSystem()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    let sheet = sheet(model)
    let before = VoiceOver.names(shownBy: sheet)
    try #require(before.contains("Add to Cursor"))
    system.missingApps = ["com.todesktop.230313mzl4w4u92"]
    model.refresh()
    #expect(
      VoiceOver.names(shownBy: sheet)
        == before.map { $0 == "Add to Cursor" ? "Not installed" : $0 })
  }

  @Test func aFailedOpenLeavesTheRowsBelowWhereTheyAre() async throws {
    let system = FakeSystem()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    let sheet = sheet(model)
    let height = sheet.fittingSize.height
    system.opens = false
    model.openSetup(try AgentSetupTests.setup(.cursor, in: model.setups))
    #expect(VoiceOver.names(shownBy: sheet).contains("Couldn't open"))
    #expect(sheet.fittingSize.height == height)
    await model.installSetup(try AgentSetupTests.setup(.claudeDesktop, in: model.setups))
    #expect(VoiceOver.names(shownBy: sheet).contains("Claude Desktop, Couldn't open"))
    #expect(sheet.fittingSize.height == height)
  }

  @Test(arguments: ["Copy command", "Copy JSON", "Copy path"])
  func aButtonKeepsItsWidthWhileItSaysCopied(_ title: String) {
    func width(isCopied: Bool) -> CGFloat {
      NSHostingView(rootView: AgentButtonLabel(title: title, isCopied: isCopied))
        .fittingSize.width
    }
    #expect(width(isCopied: true) == width(isCopied: false))
  }

  @Test func eachButtonSetsUpItsOwnApp() async throws {
    let board = Throwaway.pasteboard()
    let system = FakeSystem()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences(),
      pasteboard: PasteboardWriter(pasteboard: board))
    let sheet = sheet(model)
    VoiceOver.press("Copy path for Claude Duet", shownBy: sheet)
    #expect(board.string(forType: .string) == "/example/home/Thoughts")
    VoiceOver.press("Copy command for Codex", shownBy: sheet)
    #expect(board.string(forType: .string)?.hasPrefix("codex mcp add thoughts ") == true)
    let names = VoiceOver.names(shownBy: sheet)
    #expect(names.contains("Copied"))
    #expect(!names.contains("Copy command for Codex"))
    VoiceOver.press("Add to VS Code", shownBy: sheet)
    #expect(system.opened.map(\.scheme) == ["vscode"])
    VoiceOver.press("Add to Claude", shownBy: sheet)
    for _ in 0..<250 where system.openedFiles.isEmpty {
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(system.openedFiles.map(\.file.lastPathComponent) == ["thoughts.mcpb"])
  }

  @Test func theClaudeDuetNoteShowsTheFolderInFinder() throws {
    let system = FakeSystem()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    let note = VoiceOver.host(DuetNote(model: model), width: 300)
    #expect(
      VoiceOver.names(shownBy: note) == [
        "Now add it in Claude Duet",
        "Open Settings, This Mac, and add this folder. Claude Duet can read your thoughts but not change them.",
        "Show in Finder",
      ])
    VoiceOver.press("Show in Finder", shownBy: note)
    #expect(system.revealed.map(\.path) == ["/example/home/Thoughts"])
  }

  @Test func chooseReadsTheAppsAgainAndOpensTheSheet() throws {
    let system = FakeSystem()
    system.opens = false
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    model.openSetup(try AgentSetupTests.setup(.cursor, in: model.setups))
    var isOpen = false
    let group = VoiceOver.host(
      VStack(spacing: 0) {
        AgentsSection(model: model, showsAgents: Binding(get: { isOpen }, set: { isOpen = $0 }))
      })
    #expect(
      VoiceOver.names(shownBy: group) == [
        "Connect an agent, Let Claude, Codex, Cursor and others use your thoughts.",
        "Choose an agent", "Command line tool", "Not installed", "Install command line tool",
      ])
    system.missingApps = ["com.todesktop.230313mzl4w4u92"]
    VoiceOver.press("Choose an agent", shownBy: group)
    #expect(isOpen)
    #expect(model.missing == [.cursor])
    #expect(model.openFailed == nil)
  }

  @Test func outsideApplicationsTheGroupOnlySaysWhatToDo() throws {
    let moved = URL(
      fileURLWithPath: "/private/var/folders/ab/cd/T/AppTranslocation/1234-5678/d/Thoughts.app")
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences(), bundle: moved)
    let group = VStack(spacing: 0) {
      AgentsSection(model: model, showsAgents: .constant(false))
    }
    #expect(
      VoiceOver.names(in: group) == [
        "Connect an agent, Move Thoughts to Applications, then open it again."
      ])
  }
}

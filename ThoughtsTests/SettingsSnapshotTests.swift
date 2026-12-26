import AppKit
import SwiftUI
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct SettingsSnapshotTests {
  static func tone(_ appearance: NSAppearance.Name) -> String {
    appearance == .aqua ? "light" : "dark"
  }

  static func check(
    _ view: some View, size: CGSize, appearance: NSAppearance.Name, name: String
  ) throws {
    let url = try SnapshotRenderer.render(
      view, size: size, appearance: appearance, name: "\(name)-\(tone(appearance))")
    let bitmap = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
    #expect(bitmap.pixelsWide == Int(size.width) * SnapshotRenderer.scale)
    #expect(bitmap.pixelsHigh == Int(size.height) * SnapshotRenderer.scale)
    #expect(SnapshotTests.colorCount(of: bitmap) > 1)
  }

  static func firstRun(
    step: FirstRunStep, access: NSPasteboard.AccessBehavior = .ask, trusted: Bool = true,
    method: CaptureMethod = .doubleTap(.shift), shortcutText: String? = nil
  ) throws -> FirstRunModel {
    let system = FakeSystem()
    system.trusted = trusted
    system.access = access
    let preferences = try SettingsFixtures.preferences()
    preferences.captureMethod = method
    let model = try SettingsFixtures.firstRun(
      system: system, preferences: preferences, captureShortcutText: shortcutText)
    let target = FirstRunStep.allCases.firstIndex(of: step) ?? 0
    for _ in 0..<target {
      if model.step == .accessibility && !trusted { break }
      model.advance()
    }
    return model
  }

  static func folder(_ path: String) -> URL {
    SettingsFixtures.home.appendingPathComponent(path, isDirectory: true)
  }

  static func settings(
    system: FakeSystem = FakeSystem(), access: NSPasteboard.AccessBehavior = .ask,
    login: LoginStatus = .on, mover: StorageMover = SettingsFixtures.mover(),
    watched: [URL] = [folder("Pictures/Shots")]
  ) throws -> SettingsModel {
    let preferences = try SettingsFixtures.preferences()
    preferences.watchedFolders = watched
    let fakeLogin = FakeLogin()
    fakeLogin.status = login
    system.access = access
    return try SettingsFixtures.settings(
      system: system, preferences: preferences, login: fakeLogin, mover: mover)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func firstRunSteps(_ appearance: NSAppearance.Name) throws {
    let steps: [(FirstRunStep, String)] = [
      (.summonKey, "1-summon-key"), (.gesture, "2-capture-gesture"),
      (.accessibility, "3-permissions-allowed"), (.storage, "4-storage-folder"),
      (.clipboard, "5-clipboard"),
    ]
    for (step, name) in steps {
      let model = try Self.firstRun(step: step)
      #expect(model.step == step)
      try Self.check(
        FirstRunView(model: model), size: FirstRunView.size, appearance: appearance,
        name: "first-run-\(name)")
    }
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func firstRunVariants(_ appearance: NSAppearance.Name) throws {
    let waiting = try Self.firstRun(step: .accessibility, trusted: false)
    #expect(waiting.step == .accessibility)
    #expect(!waiting.canContinue)
    waiting.openAccessibility()
    #expect(waiting.accessibilityRequested)
    try Self.check(
      FirstRunView(model: waiting), size: FirstRunView.size, appearance: appearance,
      name: "first-run-3-permissions-waiting")
    let alwaysAllowed = try Self.firstRun(step: .clipboard, access: .alwaysAllow)
    try Self.check(
      FirstRunView(model: alwaysAllowed), size: FirstRunView.size, appearance: appearance,
      name: "first-run-5-clipboard-always-allow")
    let gestureOff = try Self.firstRun(step: .clipboard, method: .off)
    try Self.check(
      FirstRunView(model: gestureOff), size: FirstRunView.size, appearance: appearance,
      name: "first-run-5-clipboard-gesture-off")
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func firstRunWithAShortcut(_ appearance: NSAppearance.Name) throws {
    let chosen = try Self.firstRun(step: .gesture, method: .shortcut, shortcutText: "⌃⌥K")
    #expect(chosen.step == .gesture)
    try Self.check(
      FirstRunView(model: chosen), size: FirstRunView.size, appearance: appearance,
      name: "first-run-2-capture-shortcut")
    let clipboard = try Self.firstRun(step: .clipboard, method: .shortcut, shortcutText: "⌃⌥K")
    #expect(clipboard.step == .clipboard)
    try Self.check(
      FirstRunView(model: clipboard), size: FirstRunView.size, appearance: appearance,
      name: "first-run-5-clipboard-shortcut")
  }

  static func checkPage(
    _ model: SettingsModel, appearance: NSAppearance.Name, name: String
  ) throws {
    try checkFitted(
      SettingsPage(model: model, showsAgents: .constant(false)).frame(width: 520)
        .background(SettingsBackdrop()),
      appearance: appearance, name: name)
  }

  static func checkGroup<Rows: View>(
    _ title: LocalizedStringKey, appearance: NSAppearance.Name, name: String,
    @ViewBuilder rows: () -> Rows
  ) throws {
    try checkFitted(
      SettingsGroup(title: title, content: rows).frame(width: 476).padding(11)
        .background(SettingsBackdrop()),
      appearance: appearance, name: name)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func settingsPage(_ appearance: NSAppearance.Name) async throws {
    try Self.checkPage(try Self.settings(), appearance: appearance, name: "settings")
    let system = FakeSystem()
    let long = Self.folder("Documents/Research for the winter term/Screenshots of every source")
    let busy = try Self.settings(
      system: system, access: .alwaysDeny, login: .requiresApproval,
      mover: SettingsFixtures.mover(exists: { _ in false }),
      watched: [Self.folder("Pictures/Shots"), long])
    busy.preferences.captureMethod = .shortcut
    busy.preferences.showsMenuBarIcon = false
    system.picks = [long]
    await busy.addWatchedFolder()
    try Self.checkPage(busy, appearance: appearance, name: "settings-every-note")
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func captureStates(_ appearance: NSAppearance.Name) throws {
    let allowed = try Self.settings(access: .alwaysAllow, watched: [])
    try Self.checkGroup("Capture", appearance: appearance, name: "settings-capture-allowed") {
      SavingSettings(model: allowed)
    }
    let off = try Self.settings()
    off.preferences.offersEnabled = false
    try Self.checkGroup("Capture", appearance: appearance, name: "settings-capture-off") {
      SavingSettings(model: off)
    }
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func storageStates(_ appearance: NSAppearance.Name) async throws {
    let long = Self.folder(
      "Documents/Research for the winter term/Thoughts and shots of every source")
    for (exists, name) in [
      (true, "settings-storage-long"), (false, "settings-storage-long-missing"),
    ] {
      let model = try Self.settings(
        mover: SettingsFixtures.mover(folder: long, exists: { _ in exists }))
      try Self.checkGroup("Storage", appearance: appearance, name: name) {
        StorageSection(model: model)
      }
    }
    let hold = Hold()
    let system = FakeSystem()
    system.picks = [long]
    let moving = try Self.settings(system: system, mover: WindowFrontTests.holdingMover(hold))
    let move = Task { await moving.moveStorage() }
    await hold.waitForArrivals(1)
    try Self.checkGroup("Storage", appearance: appearance, name: "settings-storage-moving") {
      StorageSection(model: moving)
    }
    hold.release()
    await move.value
  }

  static func checkFitted(
    _ view: some View, appearance: NSAppearance.Name, name: String
  ) throws {
    let fitting = NSHostingView(rootView: view).fittingSize
    let size = CGSize(width: fitting.width.rounded(.up), height: fitting.height.rounded(.up))
    try check(view, size: size, appearance: appearance, name: name)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func agentsSheet(_ appearance: NSAppearance.Name) async throws {
    let system = FakeSystem()
    let ready = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    try Self.checkFitted(AgentsSheet(model: ready), appearance: appearance, name: "agents-sheet")
    try Self.checkFitted(DuetNote(model: ready), appearance: appearance, name: "agents-duet-note")
    system.opens = false
    await ready.installSetup(try AgentSetupTests.setup(.claudeDesktop, in: ready.setups))
    #expect(ready.openFailed == .claudeDesktop)
    try Self.checkFitted(
      AgentsSheet(model: ready), appearance: appearance, name: "agents-sheet-claude-failed")
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func agentsSheetWithProblems(_ appearance: NSAppearance.Name) throws {
    let lmStudio = try AgentSetupTests.app("0.3.2")
    defer { try? FileManager.default.removeItem(at: lmStudio.deletingLastPathComponent()) }
    let system = FakeSystem()
    system.missingApps = ["com.anthropic.claudefordesktop", "dev.zed.Zed"]
    system.appLocations["ai.elementlabs.lmstudio"] = lmStudio
    system.opens = false
    let iCloud = SettingsFixtures.home.appendingPathComponent(
      "Library/Mobile Documents/com~apple~CloudDocs/Thoughts", isDirectory: true)
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences(),
      mover: SettingsFixtures.mover(folder: iCloud))
    model.copySetup(try AgentSetupTests.setup(.claudeCode, in: model.setups))
    model.openSetup(try AgentSetupTests.setup(.cursor, in: model.setups))
    try Self.checkFitted(
      AgentsSheet(model: model), appearance: appearance, name: "agents-sheet-problems")
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func agentsTranslocated(_ appearance: NSAppearance.Name) throws {
    let moved = URL(
      fileURLWithPath: "/private/var/folders/ab/cd/T/AppTranslocation/1234-5678/d/Thoughts.app")
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences(), bundle: moved)
    try Self.checkGroup("Agents", appearance: appearance, name: "settings-agents-translocated") {
      AgentsSection(model: model, showsAgents: .constant(false))
    }
  }
}

private struct SettingsBackdrop: View {
  @Environment(\.colorScheme) private var colorScheme

  var body: some View { Palette(scheme: colorScheme).settingsWindow }
}

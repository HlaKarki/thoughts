import AppKit
import Foundation
import SwiftUI
import Testing
import ThoughtsCore

@testable import Thoughts

@Suite(.throwaway)
struct StorageMoverTests {
  struct Late: Error {}

  @Test func aMoveThatThrowsAfterLandingStillRelocatesTheIndex() throws {
    let log = CallLog()
    let state = Folder(URL(fileURLWithPath: "/example/home/Thoughts"))
    let mover = StorageMover(
      current: { state.url },
      stop: { log.add("stop") },
      apply: {
        state.url = $0
        throw Late()
      },
      relocate: { log.add("relocate \($0.path)") },
      restart: { log.add("restart") })
    let destination = URL(fileURLWithPath: "/example/home/Moved")
    #expect(throws: Late.self) { try mover.run(to: destination) }
    #expect(log.events == ["stop", "relocate /example/home/Moved", "restart"])
  }

  @Test func aMoveThatNeverHappenedLeavesTheIndexAlone() throws {
    let log = CallLog()
    let mover = StorageMover(
      current: { URL(fileURLWithPath: "/example/home/Thoughts") },
      stop: { log.add("stop") },
      apply: { _ in throw ThoughtsError.folderNotEmpty(["a.txt"]) },
      relocate: { log.add("relocate \($0.path)") },
      restart: { log.add("restart") })
    #expect(throws: ThoughtsError.folderNotEmpty(["a.txt"])) {
      try mover.run(to: URL(fileURLWithPath: "/example/home/Other"))
    }
    #expect(log.events == ["stop", "restart"])
  }

  @Test func aRealMoveRelocatesAndFollowsTheNewFolder() throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("ThoughtsMoverTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let location = StorageLocation(appName: "ThoughtsTests", environment: [:], home: root)
    let log = CallLog()
    let mover = StorageMover(
      current: { try location.configuredFolder() },
      stop: { log.add("stop") },
      apply: { try location.move(to: $0) },
      relocate: { log.add("relocate \($0.lastPathComponent)") },
      restart: { log.add("restart") })
    let destination = root.appendingPathComponent("Moved", isDirectory: true)
    #expect(try mover.run(to: destination).lastPathComponent == "Moved")
    #expect(log.events == ["stop", "relocate Moved", "restart"])
    #expect(try location.resolve().lastPathComponent == "Moved")
  }

  @Test func aDestinationWithFilesIsRefusedAndNamesThem() throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("ThoughtsMoverTests-\(UUID().uuidString)", isDirectory: true)
    let destination = root.appendingPathComponent("Busy", isDirectory: true)
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try Data().write(to: destination.appendingPathComponent("notes.txt"))
    let location = StorageLocation(appName: "ThoughtsTests", environment: [:], home: root)
    let log = CallLog()
    let mover = StorageMover(
      current: { try location.configuredFolder() },
      stop: {},
      apply: { try location.move(to: $0) },
      relocate: { log.add("relocate \($0.lastPathComponent)") },
      restart: {})
    do {
      _ = try mover.run(to: destination)
      Issue.record("The move should have been refused")
    } catch {
      #expect(error as? ThoughtsError == .folderNotEmpty(["notes.txt"]))
      #expect(StorageMover.message(for: error).contains("notes.txt"))
    }
    #expect(log.events.isEmpty)
  }

  final class Folder: @unchecked Sendable {
    var url: URL

    init(_ url: URL) {
      self.url = url
    }
  }
}

@MainActor
@Suite(.throwaway)
struct SettingsModelTests {
  @Test func openPrivacyAndSecurityGoesStraightToPasteFromOtherApps() throws {
    let system = FakeSystem()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    model.openClipboardSettings()
    #expect(
      system.opened.map(\.absoluteString) == [
        "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard"
      ])
  }

  private func trailingInk<Content: View>(of content: Content) throws -> CGFloat {
    let width: CGFloat = 460
    let hosting = NSHostingView(rootView: content.frame(width: width))
    hosting.appearance = NSAppearance(named: .aqua)
    hosting.frame = CGRect(x: 0, y: 0, width: width, height: 80)
    hosting.layoutSubtreeIfNeeded()
    let bitmap = try #require(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    let scale = CGFloat(bitmap.pixelsWide) / width
    for x in stride(from: bitmap.pixelsWide - 1, through: 0, by: -1) {
      for y in 0..<bitmap.pixelsHigh {
        let color = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
        if color.alphaComponent > 0.02 { return CGFloat(x + 1) / scale }
      }
    }
    return 0
  }

  private func pasteRow(_ access: NSPasteboard.AccessBehavior) throws -> ClipboardAccessRow {
    let system = FakeSystem()
    system.access = access
    return ClipboardAccessRow(
      model: try SettingsFixtures.settings(
        system: system, preferences: SettingsFixtures.preferences()))
  }

  @Test func thePasteStatusEndsWhereTheButtonEnds() throws {
    let status = try trailingInk(of: pasteRow(.alwaysAllow))
    let button = try trailingInk(of: pasteRow(.alwaysDeny))
    #expect(status > 0)
    #expect(abs(status - button) <= 1)
  }

  @Test func everyControlEndsWhereTheSwitchesEnd() throws {
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences())
    let toggle = try trailingInk(
      of: SettingsRow(title: "Switch") { SettingsSwitch(title: "Switch", isOn: .constant(true)) })
    #expect(toggle > 0)
    let rows: [(String, AnyView)] = [
      ("summon key", AnyView(ShortcutRow(title: "Summon key", name: .summon))),
      ("storage menu", AnyView(StorageSection(model: model))),
      (
        "stop button",
        AnyView(WatchedFolderRow(path: "~/Shots") { StopWatchingButton(path: "~/Shots") {} })
      ),
    ]
    for (name, row) in rows {
      let end = try trailingInk(of: row)
      #expect(abs(end - toggle) <= 1, "the \(name) ends at \(end), the switch at \(toggle)")
    }
  }

  @Test func addedFoldersSkipDuplicatesOfTheScreenshotLocation() async throws {
    let system = FakeSystem()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    let shots = URL(fileURLWithPath: "/example/home/Pictures/Shots", isDirectory: true)
    system.picks = [model.screenshotFolder, shots, shots]
    await model.addWatchedFolder()
    await model.addWatchedFolder()
    await model.addWatchedFolder()
    #expect(model.preferences.watchedFolders == [shots])
  }

  @Test func addingAFolderThatIsAlreadyWatchedSaysSoOnScreenAndToVoiceOver() async throws {
    let system = FakeSystem()
    let spoken = CallLog()
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences(), announce: { spoken.add($0) })
    let shots = URL(fileURLWithPath: "/example/home/Pictures/Shots", isDirectory: true)
    system.picks = [model.screenshotFolder, shots, shots]
    await model.addWatchedFolder()
    #expect(model.watchedFolderNote == "Screenshots are already watched")
    await model.addWatchedFolder()
    #expect(model.watchedFolderNote == nil)
    await model.addWatchedFolder()
    #expect(model.watchedFolderNote == "That folder is already watched")
    #expect(
      spoken.events == ["Screenshots are already watched", "That folder is already watched"])
    model.removeWatchedFolder(shots)
    #expect(model.watchedFolderNote == nil)
  }

  @Test func onlyAnAddedFolderCanBeRemoved() throws {
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences())
    let shots = URL(fileURLWithPath: "/example/home/Pictures/Shots", isDirectory: true)
    let work = URL(fileURLWithPath: "/Volumes/Work/Shots", isDirectory: true)
    model.preferences.watchedFolders = [shots, work]
    model.removeWatchedFolder(model.screenshotFolder)
    #expect(model.preferences.watchedFolders == [shots, work])
    model.removeWatchedFolder(shots)
    #expect(model.preferences.watchedFolders == [work])
  }

  @Test func loginToggleFollowsTheService() throws {
    let login = FakeLogin()
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences(), login: login)
    model.setLogin(true)
    #expect(model.loginStatus == .on)
    login.status = .requiresApproval
    model.refresh()
    #expect(model.loginIsOn)
    model.openLoginSettings()
    #expect(login.openedSettings == 1)
    login.status = .off
    login.failure = StorageMoverTests.Late()
    model.setLogin(true)
    #expect(!model.loginIsOn)
  }

  @Test func notesStayUntilSettingsOpensAgain() async throws {
    let system = FakeSystem()
    system.opens = false
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences())
    model.openSetup(try AgentSetupTests.setup(.cursor, in: model.setups))
    system.picks = [model.screenshotFolder]
    await model.addWatchedFolder()
    model.reread()
    #expect(model.openFailed == .cursor)
    #expect(model.watchedFolderNote == "Screenshots are already watched")
    model.refresh()
    #expect(model.openFailed == nil)
    #expect(model.watchedFolderNote == nil)
  }

  @Test func aFolderOnItsWayToANewPlaceIsNotMissing() async throws {
    let hold = Hold()
    defer { hold.release() }
    let system = FakeSystem()
    system.picks = [SettingsFixtures.home.appendingPathComponent("Documents/Thoughts")]
    let folder = SettingsFixtures.home.appendingPathComponent("Thoughts", isDirectory: true)
    let isThere = Flag(true)
    let model = try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences(),
      mover: StorageMover(
        current: { folder }, stop: {},
        apply: { _ in
          isThere.value = false
          hold.pass()
          isThere.value = true
        }, relocate: { _ in }, restart: {}, exists: { _ in isThere.value }))
    let moving = Task { await model.moveStorage() }
    await hold.waitForArrivals(1)
    model.reread()
    #expect(!model.storageMissing)
    hold.release()
    await moving.value
  }

  @Test func pathsShortenTheHomeFolder() {
    #expect(
      PathText.abbreviated(
        URL(fileURLWithPath: "/example/home/Desktop"), home: SettingsFixtures.home) == "~/Desktop")
    #expect(
      PathText.abbreviated(URL(fileURLWithPath: "/Volumes/Work/Shots"), home: SettingsFixtures.home)
        == "/Volumes/Work/Shots")
  }
}

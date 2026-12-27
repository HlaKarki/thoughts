import AppKit
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct SettingsGroupsTests {
  private let shots = SettingsFixtures.home.appendingPathComponent(
    "Pictures/Shots", isDirectory: true)
  private let work = URL(fileURLWithPath: "/Volumes/Work/Shots", isDirectory: true)

  private func settings(
    system: FakeSystem = FakeSystem(), login: FakeLogin = FakeLogin(),
    mover: StorageMover = SettingsFixtures.mover(), watched: [URL] = []
  ) throws -> SettingsModel {
    let preferences = try SettingsFixtures.preferences()
    preferences.watchedFolders = watched
    return try SettingsFixtures.settings(
      system: system, preferences: preferences, login: login, mover: mover)
  }

  private func host<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> NSView {
    VoiceOver.host(VStack(spacing: 0) { rows() })
  }

  private func hostPage(_ model: SettingsModel) -> NSView {
    VoiceOver.host(SettingsPage(model: model, showsAgents: .constant(false)), width: 520)
  }

  @Test func everyGroupTitleIsAHeading() throws {
    let page = hostPage(try settings())
    #expect(
      VoiceOver.headings(shownBy: page) == ["Shortcuts", "Capture", "Storage", "General", "Agents"])
  }

  @Test func onlyACaptureShortcutOrAnAddedFolderMakesThePageTaller() async throws {
    let system = FakeSystem()
    system.access = .ask
    let login = FakeLogin()
    let exists = Flag(true)
    let model = try settings(
      system: system, login: login, mover: SettingsFixtures.mover(exists: { _ in exists.value }),
      watched: [shots])
    #expect(hostPage(model).frame.height == 886)

    system.access = .alwaysDeny
    login.status = .requiresApproval
    exists.value = false
    model.refresh()
    #expect(hostPage(model).frame.height == 886, "paste blocked, login waiting, folder missing")
    model.preferences.showsMenuBarIcon = false
    #expect(hostPage(model).frame.height == 886, "menu bar icon hidden")
    system.picks = [shots]
    await model.addWatchedFolder()
    #expect(hostPage(model).frame.height == 886, "folder already watched")
    model.preferences.offersEnabled = false
    #expect(hostPage(model).frame.height == 886, "offer off")

    model.preferences.captureMethod = .shortcut
    #expect(hostPage(model).frame.height == 931, "capture shortcut")
    model.preferences.watchedFolders = [shots, work]
    #expect(hostPage(model).frame.height == 961, "second folder")
  }

  @Test func theCaptureShortcutHasItsOwnRowOnlyWhileItIsTheGesture() throws {
    let model = try settings()
    let always = ["Summon key", "Summon key", "Capture gesture", "Capture gesture"]
    #expect(VoiceOver.names(shownBy: host { KeysSettings(model: model) }) == always)
    model.preferences.captureMethod = .shortcut
    #expect(
      VoiceOver.names(shownBy: host { KeysSettings(model: model) })
        == always + ["Shortcut", "Shortcut"])
  }

  @Test func theShortcutFieldsAreEquallyWideAndEndAtTheRowsEdge() throws {
    func fields(in view: NSView) -> [NSView] {
      (view is NSSearchField ? [view] : []) + view.subviews.flatMap { fields(in: $0) }
    }
    let model = try settings()
    model.preferences.captureMethod = .shortcut
    let card = host { KeysSettings(model: model) }
    card.layoutSubtreeIfNeeded()
    let frames = fields(in: card).map { $0.convert($0.bounds, to: card) }
    #expect(frames.map(\.width) == [170, 170])
    #expect(frames.map(\.maxX) == [464, 464])
  }

  @Test func thePasteRowSaysWhatThoughtsMayDo() throws {
    func names(_ access: NSPasteboard.AccessBehavior) throws -> [String] {
      let system = FakeSystem()
      system.access = access
      let model = try settings(system: system)
      return VoiceOver.names(shownBy: host { ClipboardAccessRow(model: model) })
    }
    #expect(
      try names(.alwaysAllow) == [
        "Paste from other apps, Needed for image previews.", "Allowed",
      ])
    for access in [NSPasteboard.AccessBehavior.ask, .default] {
      #expect(
        try names(access) == [
          "Paste from other apps, Needed for image previews.", "Asks permission",
          "Open Privacy & Security",
        ])
    }
    #expect(
      try names(.alwaysDeny) == [
        "Paste from other apps, Offers show no preview.", "Blocked", "Open Privacy & Security",
      ])
  }

  @Test func theCaptureCardListsEachWatchedFolderWithItsOwnStopButton() throws {
    let system = FakeSystem()
    system.access = .ask
    let model = try settings(system: system, watched: [shots, work])
    let card = host { SavingSettings(model: model) }
    #expect(
      VoiceOver.names(shownBy: card) == [
        "Offer to keep copied images, A small offer appears when you copy an image.",
        "Offer to keep copied images",
        "Paste from other apps, Needed for image previews.", "Asks permission",
        "Open Privacy & Security",
        "Watched folders, New images saved in these folders get the same offer.", "Add Folder…",
        "~/Desktop, Screenshot location",
        "~/Pictures/Shots", "Stop watching ~/Pictures/Shots",
        "/Volumes/Work/Shots", "Stop watching /Volumes/Work/Shots",
        "Play a sound when a thought is saved", "Play a sound when a thought is saved",
      ])
    VoiceOver.press("Stop watching ~/Pictures/Shots", shownBy: card)
    #expect(model.preferences.watchedFolders == [work])
    VoiceOver.press("Open Privacy & Security", shownBy: card)
    #expect(system.opened.count == 1)
  }

  @Test func theScreenshotRowFollowsMacOSWhileSettingsIsOpen() async throws {
    let macOS = try Throwaway.defaults()
    let isThere = Flag(true)
    let model = try SettingsFixtures.settings(
      system: FakeSystem(), preferences: SettingsFixtures.preferences(),
      screenshots: ScreenshotLocation(
        defaults: macOS, home: SettingsFixtures.home, isFolder: { _ in isThere.value }))
    let card = host { WatchedFoldersSection(model: model) }
    func row() -> String? {
      VoiceOver.names(shownBy: card).first { $0.hasSuffix("Screenshot location") }
    }
    #expect(row() == "~/Desktop, Screenshot location")
    macOS.set("~/Pictures", forKey: ScreenshotLocation.key)
    #expect(await PanelHarness.waitUntil { row() == "~/Pictures, Screenshot location" })
    isThere.value = false
    model.reread()
    #expect(row() == "~/Desktop, Screenshot location")
  }

  @Test func addFolderListsTheFolderAndSaysWhenItIsAlreadyWatched() async throws {
    let system = FakeSystem()
    system.picks = [shots, shots]
    let model = try settings(system: system)
    let card = host { WatchedFoldersSection(model: model) }
    VoiceOver.press("Add Folder…", shownBy: card)
    #expect(
      await PanelHarness.waitUntil {
        VoiceOver.names(shownBy: card).contains("Stop watching ~/Pictures/Shots")
      })
    VoiceOver.press("Add Folder…", shownBy: card)
    #expect(
      await PanelHarness.waitUntil {
        VoiceOver.names(shownBy: card).first == "Watched folders, That folder is already watched"
      })
  }

  @Test func withTheOfferOffItsRowsDoNothing() throws {
    let system = FakeSystem()
    system.access = .ask
    let model = try settings(system: system, watched: [shots])
    model.preferences.offersEnabled = false
    let card = host { SavingSettings(model: model) }
    VoiceOver.press("Open Privacy & Security", shownBy: card)
    VoiceOver.press("Stop watching ~/Pictures/Shots", shownBy: card)
    #expect(system.opened.isEmpty)
    #expect(model.preferences.watchedFolders == [shots])
  }

  @Test func everySwitchChangesItsOwnSetting() throws {
    let model = try settings()
    let card = host {
      SavingSettings(model: model)
      PanelSettings(model: model)
    }
    func press(_ name: String, from value: String) -> [Bool] {
      VoiceOver.press(VoiceOver.Element(name: name, value: value), shownBy: card)
      let preferences = model.preferences
      return [
        preferences.offersEnabled, preferences.soundEnabled, preferences.showsMenuBarIcon,
        model.loginIsOn,
      ]
    }
    #expect(press("Offer to keep copied images", from: "1") == [false, true, true, false])
    #expect(
      press("Play a sound when a thought is saved", from: "1") == [false, false, true, false])
    #expect(press("Show Thoughts in the menu bar", from: "1") == [false, false, false, false])
    #expect(press("Open at login", from: "0") == [false, false, false, true])
  }

  @Test func theStorageRowShowsThePathAndSaysWhenAMoveRuns() async throws {
    func row(_ value: String) -> [VoiceOver.Element] {
      [
        VoiceOver.Element(name: "Storage folder, ~/Thoughts"),
        VoiceOver.Element(name: "Storage folder", value: value),
      ]
    }
    let hold = Hold()
    let system = FakeSystem()
    system.picks = [work]
    let model = try settings(system: system, mover: WindowFrontTests.holdingMover(hold))
    let card = host { StorageSection(model: model) }
    #expect(VoiceOver.elements(shownBy: card) == row("~/Thoughts"))
    let move = Task { await model.moveStorage() }
    await hold.waitForArrivals(1)
    #expect(VoiceOver.elements(shownBy: card) == row("Moving…"))
    hold.release()
    await move.value
    #expect(VoiceOver.elements(shownBy: card) == row("~/Thoughts"))
  }

  @Test func aMissingStorageFolderSaysHowToPointToIt() throws {
    let model = try settings(mover: SettingsFixtures.mover(exists: { _ in false }))
    #expect(
      VoiceOver.names(shownBy: host { StorageSection(model: model) }) == [
        "Storage folder, Folder not found. Use Change… to point to it.", "Storage folder",
      ])
  }

  @Test func aNarrowRowWrapsItsWarningInsteadOfCuttingIt() throws {
    let folder = SettingsFixtures.home.appendingPathComponent(
      "Thoughts and shots of every source", isDirectory: true)
    let model = try settings(mover: SettingsFixtures.mover(folder: folder, exists: { _ in false }))
    #expect(VoiceOver.host(StorageSection(model: model), width: 476).frame.height == 56)
    #expect(VoiceOver.host(StorageSection(model: model), width: 440).frame.height > 56)
  }

  @Test func theStorageMenuShowsTheFolderInFinderAndStartsAMove() async throws {
    let system = FakeSystem()
    system.picks = [work]
    let log = CallLog()
    let model = try settings(system: system, mover: SettingsFixtures.mover(log: log))
    let items = host { StorageMenuItems(model: model) }
    VoiceOver.press("Show in Finder", shownBy: items)
    #expect(system.revealed.map(\.path) == ["/example/home/Thoughts"])
    VoiceOver.press("Change…", shownBy: items)
    #expect(await PanelHarness.waitUntil { log.events.contains("apply /Volumes/Work/Shots") })
  }

  @Test func theStorageMenuCannotShowAMissingFolder() throws {
    let system = FakeSystem()
    let model = try settings(
      system: system, mover: SettingsFixtures.mover(exists: { _ in false }))
    VoiceOver.press("Show in Finder", shownBy: host { StorageMenuItems(model: model) })
    #expect(system.revealed.isEmpty)
  }

  @Test func theGeneralRowsExplainThemselvesOnlyWhenTheyMust() throws {
    let login = FakeLogin()
    let model = try settings(login: login)
    #expect(
      VoiceOver.names(shownBy: host { PanelSettings(model: model) }) == [
        "Show Thoughts in the menu bar", "Show Thoughts in the menu bar",
        "Open at login", "Open at login",
      ])
    model.preferences.showsMenuBarIcon = false
    login.status = .requiresApproval
    model.refresh()
    let card = host { PanelSettings(model: model) }
    let reach = "Press the summon key or open Thoughts again to show the panel."
    #expect(
      VoiceOver.names(shownBy: card) == [
        "Show Thoughts in the menu bar, \(reach)", "Show Thoughts in the menu bar",
        "Open at login, macOS needs your approval first.", "Open Login Items", "Open at login",
      ])
    VoiceOver.press("Open Login Items", shownBy: card)
    #expect(login.openedSettings == 1)
  }
}

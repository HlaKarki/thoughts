import AppKit
import KeyboardShortcuts
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct MenuBarMenuTests {
  @MainActor
  final class Log {
    var events: [String] = []
    var opens = 0
    var summon: [(name: KeyboardShortcuts.Name, enabled: Bool)] = []
  }

  @MainActor
  final class Queue {
    var work: [@MainActor () -> Void] = []
  }

  @MainActor
  final class Rig {
    let updates = UpdateMenuItem()
    let log = Log()
    let shared: SharedMenuItems
    let menuBar: MenuBarMenu
    let name = KeyboardShortcuts.Name("thoughts.tests.\(UUID().uuidString)")
    let queue = Queue()

    init(wired: Bool = true) {
      let log = log
      var openSettings: (@MainActor () -> Void)?
      var checkForUpdates: (@MainActor () -> Void)?
      var openFolder: (@MainActor () -> Void)?
      if wired {
        openSettings = { log.events.append("settings") }
        checkForUpdates = { log.events.append("updates") }
        openFolder = { log.events.append("folder") }
      }
      shared = SharedMenuItems(
        updates: updates, openSettings: openSettings, checkForUpdates: checkForUpdates,
        openFolder: openFolder, quit: { log.events.append("quit") })
      menuBar = MenuBarMenu(
        shared: shared, summon: name, setSummonEnabled: { log.summon.append(($0, $1)) },
        afterTracking: { [queue] work in queue.work.append(work) })
      menuBar.onShow = { log.events.append("show") }
      menuBar.onOpened = { log.opens += 1 }
      menuBar.onClosed = { log.events.append("closed:\($0)") }
    }

    var queued: [@MainActor () -> Void] { queue.work }

    func runQueued() {
      let work = queue.work
      queue.work = []
      for item in work { item() }
    }

    deinit {
      let name = name
      MainActor.assumeIsolated { KeyboardShortcuts.reset(name) }
    }
  }

  static func layout(_ menu: NSMenu) -> [String] {
    menu.items.map { $0.isSeparatorItem ? "-" : $0.title }
  }

  static func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() {
      try? await Task.sleep(for: .milliseconds(2))
    }
  }

  @Test func theMenuListsItsItemsInOrderWithAndWithoutAnUpdate() {
    let rig = Rig()
    #expect(
      Self.layout(rig.menuBar.menu) == [
        "Show Thoughts", "-", "Settings…", "Open Thoughts Folder", "Check for updates…", "-",
        "Quit Thoughts",
      ])
    rig.updates.updateWillShow(handledBySparkle: false)
    rig.menuBar.menuNeedsUpdate(rig.menuBar.menu)
    #expect(
      Self.layout(rig.menuBar.menu) == [
        "Show Thoughts", "-", "Update available", "Settings…", "Open Thoughts Folder",
        "Check for updates…", "-", "Quit Thoughts",
      ])
    rig.updates.sessionWillFinish()
    rig.menuBar.menuNeedsUpdate(rig.menuBar.menu)
    #expect(rig.menuBar.menu.items.count == 7)
  }

  @Test func thePanelOnlyItemsStayOutOfTheMenuBarMenu() {
    let titles = Self.layout(Rig().menuBar.menu)
    #expect(!titles.contains("Keep open"))
    #expect(!titles.contains("Clear done"))
  }

  @Test func eachItemRunsTheSharedActionAndShowRunsTheShowPath() {
    let rig = Rig()
    rig.updates.updateWillShow(handledBySparkle: false)
    rig.menuBar.menuNeedsUpdate(rig.menuBar.menu)
    let menu = rig.menuBar.menu
    for index in [0, 2, 3, 4, 5, 7] { menu.performActionForItem(at: index) }
    #expect(rig.log.events == ["updates", "settings", "folder", "updates", "quit"])
    rig.runQueued()
    #expect(rig.log.events == ["updates", "settings", "folder", "updates", "quit", "show"])
  }

  @Test func theTitlesAndEnabledStateComeFromTheSharedDefinitionForBothMenus() throws {
    let rig = Rig(wired: false)
    rig.updates.updateWillShow(handledBySparkle: false)
    rig.menuBar.menuNeedsUpdate(rig.menuBar.menu)
    let defaults = try Throwaway.defaults()
    let more = MoreMenu(preferences: Preferences(defaults: defaults), shared: rig.shared)
    #expect(more.shared === rig.shared)
    for id in SharedMenuItem.ID.allCases {
      let definition = rig.shared.item(id)
      let item = try #require(
        rig.menuBar.menu.items.first { $0.identifier?.rawValue == id.rawValue })
      #expect(item.title == definition.title)
      #expect(item.isEnabled == definition.isEnabled)
    }
    #expect(more.shared.updateAvailable?.title == "Update available")
    #expect(rig.menuBar.menu.item(withTitle: "Settings…")?.isEnabled == false)
    #expect(rig.menuBar.menu.item(withTitle: "Quit Thoughts")?.isEnabled == true)
  }

  @Test func theCaretMenuAndTheAppMenuShowEachSharedItemsKey() throws {
    let rig = Rig()
    rig.updates.updateWillShow(handledBySparkle: false)
    rig.menuBar.menuNeedsUpdate(rig.menuBar.menu)
    let settings = try #require(rig.menuBar.menu.item(withTitle: "Settings…"))
    #expect(settings.keyEquivalent == ",")
    #expect(settings.keyEquivalentModifierMask == .command)
    let quit = try #require(rig.menuBar.menu.item(withTitle: "Quit Thoughts"))
    #expect(quit.keyEquivalent == "q")
    #expect(quit.keyEquivalentModifierMask == .command)
    let appItems = AppMenu(shared: rig.shared, appName: "Thoughts").menu.items
      .compactMap(\.submenu).flatMap(\.items)
    var inAppMenu: [SharedMenuItem.ID] = []
    for id in SharedMenuItem.ID.allCases {
      let definition = rig.shared.item(id)
      let caret = try #require(
        rig.menuBar.menu.items.first { $0.identifier?.rawValue == id.rawValue })
      #expect(caret.keyEquivalent == definition.key?.keyEquivalent ?? "", "\(id)")
      if let key = definition.key { #expect(caret.keyEquivalentModifierMask == key.modifiers) }
      if let app = appItems.first(where: { $0.title == definition.title }) {
        inAppMenu.append(id)
        #expect(app.keyEquivalent == caret.keyEquivalent, "\(id)")
        #expect(app.keyEquivalentModifierMask == caret.keyEquivalentModifierMask, "\(id)")
      }
    }
    #expect(inAppMenu == [.settings, .quit])
    #expect(rig.shared.checkForUpdates.key == nil)
    #expect(rig.shared.updateAvailable?.key == nil)
  }

  @Test func theMoreMenuShowsOnlyTheSharedKeysThatWorkInThePanel() throws {
    let rig = Rig()
    rig.updates.updateWillShow(handledBySparkle: false)
    let update = try #require(rig.shared.updateAvailable)
    #expect(
      MoreMenu.shortcut(for: rig.shared.settings) == KeyboardShortcut(",", modifiers: .command))
    #expect(rig.shared.quit.key?.shortcut == KeyboardShortcut("q", modifiers: .command))
    #expect(MoreMenu.shortcut(for: rig.shared.quit) == nil)
    #expect(MoreMenu.shortcut(for: rig.shared.checkForUpdates) == nil)
    #expect(MoreMenu.shortcut(for: update) == nil)
  }

  @Test func aMenuKeyKeepsEveryModifierInItsShortcut() {
    let key = MenuKey(character: "k", modifiers: [.command, .shift, .option, .control])
    #expect(key.keyEquivalent == "k")
    #expect(
      key.shortcut == KeyboardShortcut("k", modifiers: [.command, .shift, .option, .control]))
  }

  @Test func showThoughtsCarriesTheSummonKeyAndFollowsAChange() async throws {
    let rig = Rig()
    let first = KeyboardShortcuts.Shortcut(.k, modifiers: [.option])
    KeyboardShortcuts.setShortcut(first, for: rig.name)
    let item = try #require(rig.menuBar.menu.items.first)
    #expect(item.title == "Show Thoughts")
    await Self.waitUntil { item.keyEquivalent == "k" }
    #expect(item.keyEquivalent == "k")
    #expect(item.keyEquivalentModifierMask == [.option])

    KeyboardShortcuts.setShortcut(
      KeyboardShortcuts.Shortcut(.j, modifiers: [.control, .command]), for: rig.name)
    await Self.waitUntil { item.keyEquivalent == "j" }
    #expect(item.keyEquivalent == "j")
    #expect(item.keyEquivalentModifierMask == [.control, .command])

    KeyboardShortcuts.setShortcut(nil, for: rig.name)
    await Self.waitUntil { item.keyEquivalent == "" }
    #expect(item.keyEquivalent == "")
  }

  @Test func theSummonKeyIsOffWhileTheMenuIsOpenAndBackWhenItCloses() {
    let rig = Rig()
    rig.menuBar.menuWillOpen(rig.menuBar.menu)
    rig.menuBar.menuDidClose(rig.menuBar.menu)
    #expect(rig.log.summon.map(\.enabled) == [false, true])
    #expect(rig.log.summon.allSatisfy { $0.name == rig.name })
  }

  @Test func showThoughtsRunsOnlyAfterTheMenuHasClosedWhicheverCallbackComesFirst() {
    let rig = Rig()
    let menu = rig.menuBar.menu
    rig.menuBar.menuWillOpen(menu)
    menu.performActionForItem(at: 0)
    #expect(rig.queued.isEmpty)
    rig.menuBar.menuDidClose(menu)
    #expect(rig.queued.count == 2)
    #expect(rig.log.events.isEmpty)
    rig.runQueued()
    #expect(rig.log.events == ["closed:show", "show"])

    rig.menuBar.menuWillOpen(menu)
    rig.menuBar.menuDidClose(menu)
    #expect(rig.queued.count == 1)
    menu.performActionForItem(at: 0)
    #expect(rig.queued.count == 2)
    #expect(rig.log.events == ["closed:show", "show"])
    rig.runQueued()
    #expect(rig.log.events == ["closed:show", "show", "closed:show", "show"])
  }

  @Test func theClosedCallbackCarriesWhatWasPickedWhicheverCallbackComesFirst() {
    let rig = Rig()
    let menu = rig.menuBar.menu
    func close(pick index: Int?, before: Bool) -> String {
      rig.log.events = []
      rig.menuBar.menuWillOpen(menu)
      if before, let index { menu.performActionForItem(at: index) }
      rig.menuBar.menuDidClose(menu)
      if !before, let index { menu.performActionForItem(at: index) }
      rig.runQueued()
      return rig.log.events.first { $0.hasPrefix("closed:") } ?? ""
    }
    #expect(close(pick: nil, before: true) == "closed:none")
    #expect(close(pick: 0, before: true) == "closed:show")
    #expect(close(pick: 0, before: false) == "closed:show")
    #expect(close(pick: 2, before: true) == "closed:other")
    #expect(close(pick: 2, before: false) == "closed:other")
    #expect(close(pick: 3, before: false) == "closed:other")
    #expect(close(pick: 6, before: true) == "closed:other")
    #expect(close(pick: nil, before: false) == "closed:none")
  }

  @Test func closingTheMenuWithoutChoosingShowOnlyReportsTheCloseAfterTracking() {
    let rig = Rig()
    rig.menuBar.menuWillOpen(rig.menuBar.menu)
    #expect(rig.menuBar.isOpen)
    rig.menuBar.menuDidClose(rig.menuBar.menu)
    #expect(!rig.menuBar.isOpen)
    #expect(rig.queued.count == 1)
    #expect(rig.log.events.isEmpty)
    rig.runQueued()
    #expect(rig.log.events == ["closed:none"])
  }

  @Test func openingTheMenuTellsThePanelSoItCanDropAStaleKeyLoss() {
    let rig = Rig()
    rig.menuBar.menuWillOpen(rig.menuBar.menu)
    #expect(rig.log.opens == 1)
  }

  @Test func theShowGateHoldsAPickUntilTheCloseAndThenResets() {
    var gate = MenuShowGate()
    let beforeOpen = gate.chose()
    gate.opened()
    let whileOpen = gate.chose()
    let closingAfterAPick = gate.closed()
    gate.opened()
    let closingWithoutOne = gate.closed()
    #expect(beforeOpen)
    #expect(!whileOpen)
    #expect(closingAfterAPick)
    #expect(!closingWithoutOne)
    #expect(!gate.isOpen)
  }
}

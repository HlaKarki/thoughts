import AppKit
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct LabelMenuTests {
  private func fixture() throws -> ListFixture {
    let fixture = try ListFixture()
    try fixture.addText("one", daysAgo: 3, tags: ["agent"])
    try fixture.addText("two", daysAgo: 2, tags: ["agent", "work"])
    try fixture.addText("three", daysAgo: 1, tags: ["home"])
    try fixture.reload()
    return fixture
  }

  @Test func aPlainPickSelectsOnlyThatLabelAndCloses() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.toggle("work")
    list.strip.toggle("home")
    list.openLabelMenu()
    #expect(list.focus == .labelMenu)
    list.pickLabel("agent", additive: false)
    #expect(list.strip.selected == ["agent"])
    #expect(list.labelMenu == nil)
    #expect(list.focus == .input)
  }

  @Test func pickingTheOnlySelectedLabelReturnsToAll() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.select("work")
    list.openLabelMenu()
    list.pickLabel("work", additive: false)
    #expect(list.strip.selected.isEmpty)
    #expect(list.labelMenu == nil)
  }

  @Test func aCommandPickAddsAndKeepsTheMenuOpen() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.select("agent")
    list.openLabelMenu()
    list.pickLabel("work", additive: true)
    #expect(list.strip.selected == ["agent", "work"])
    #expect(list.labelMenu != nil)
    #expect(list.focus == .labelMenu)
    list.pickLabel("agent", additive: true)
    #expect(list.strip.selected == ["work"])
  }

  @Test func checksAndCountsFollowTheStrip() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.select("agent")
    list.openLabelMenu()
    let menu = try #require(list.labelMenu)
    let counts = ["agent": 2, "work": 1, "home": 1]
    #expect(menu.items.map(\.name) == list.strip.names)
    #expect(menu.items.map(\.count) == list.strip.names.map { counts[$0] })
    #expect(menu.items.map(\.isSelected) == list.strip.names.map { $0 == "agent" })
    list.pickLabel("home", additive: true)
    #expect(menu.items.map(\.isSelected) == list.strip.names.map { $0 != "work" })
  }

  @Test func theQueryMatchesInsideNamesAndNeverMakesALabel() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.openLabelMenu()
    let menu = try #require(list.labelMenu)
    menu.query = "or"
    #expect(menu.items.map(\.name) == ["work"])
    menu.query = "nothing"
    #expect(menu.items.isEmpty)
    #expect(menu.highlightedName == nil)
    list.perform(.labelMenuPick)
    #expect(list.strip.selected.isEmpty)
    #expect(list.labelMenu != nil)
  }

  @Test func theKeysMoveThePickAndClose() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.openLabelMenu()
    list.perform(.labelMenuMove(1))
    list.perform(.labelMenuPick)
    #expect(list.strip.selected == [list.strip.names[1]])
    #expect(list.labelMenu == nil)
    list.openLabelMenu()
    list.perform(.labelMenuClose)
    #expect(list.labelMenu == nil)
    #expect(list.focus == .input)
  }

  @Test func theMenuRoutesItsOwnKeys() {
    func command(_ key: KeyEquivalent, _ modifiers: EventModifiers = []) -> KeyCommand? {
      KeyRouter.command(
        for: KeyStroke(key: key, modifiers: modifiers), focus: .labelMenu, overlay: .labelMenu,
        inputIsEmpty: true, hasAttachment: false, labelIsSelected: false, hashtagIsActive: false)
    }
    #expect(command(.upArrow) == .labelMenuMove(-1))
    #expect(command(.downArrow) == .labelMenuMove(1))
    #expect(command(.return) == .labelMenuPick)
    #expect(command(.escape) == .labelMenuClose)
  }

  @Test func theMenuNeedsALabelAndAFreeEditor() throws {
    let fixture = try ListFixture()
    fixture.model.openLabelMenu()
    #expect(fixture.model.labelMenu == nil)
  }

  @Test func theBarOffersPickMoveClose() throws {
    let bar = ActionBar(
      focus: .labelMenu, hasEntries: true, inputIsEmpty: true, hasAttachment: false)
    let reference = HStack(spacing: 14) {
      KeyHint(label: "Pick", key: "↵")
      KeyHint(label: "Move", key: "↑↓")
      KeyHint(label: "Close", key: "esc")
    }
    .padding(.horizontal, 4)
    let width = CGSize(width: 360, height: 40)
    func render(_ view: some View) throws -> Data {
      let url = try SnapshotRenderer.render(
        view.frame(width: 360, alignment: .trailing), size: width, appearance: .aqua,
        name: "label-menu-bar-\(UUID().uuidString)")
      defer { try? FileManager.default.removeItem(at: url) }
      return try Data(contentsOf: url)
    }
    #expect(try render(bar) == render(reference))
  }

  @Test func countsOnlyTabsNotFullyLeftOfThePin() {
    let names = ["a", "b", "c", "d", "e"]
    let frames = Dictionary(
      uniqueKeysWithValues: names.enumerated().map {
        ($0.element, CGRect(x: 4 + CGFloat($0.offset) * 60, y: 0, width: 60, height: 24))
      })
    func hidden(offset: CGFloat, visible: CGFloat) -> Int {
      StripOverflow.hiddenCount(frames: frames, names: names, offset: offset, visibleWidth: visible)
    }
    #expect(hidden(offset: 0, visible: 400) == 0)
    #expect(hidden(offset: 0, visible: 200) == 2)
    #expect(hidden(offset: 100, visible: 160) == 3)
    #expect(hidden(offset: 64, visible: 180) == 2)
    #expect(hidden(offset: 70, visible: 180) == 3)
    let viewport: CGFloat = 310
    #expect(hidden(offset: 0, visible: viewport - StripPin.width) == 1)
    #expect(hidden(offset: 0, visible: viewport) == 0)
  }

  @Test func namesWithoutAFrameAreNotCounted() {
    let frames = ["a": CGRect(x: 4, y: 0, width: 60, height: 24)]
    #expect(
      StripOverflow.hiddenCount(frames: frames, names: ["a", "b"], offset: 0, visibleWidth: 100)
        == 0)
  }

  @Test func aVerticalWheelBecomesASidewaysScroll() async throws {
    let strip = LabelStripModel(names: (0..<20).map { "label-number-\($0)" })
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 360, height: 40), styleMask: [.borderless],
      backing: .buffered, defer: false)
    let hosting = NSHostingView(rootView: LabelStrip(strip: strip).frame(width: 360, height: 40))
    window.contentView = hosting
    for _ in 0..<10 {
      hosting.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(30))
    }
    func scroller(in view: NSView) -> NSScrollView? {
      if let found = view as? NSScrollView { return found }
      return view.subviews.lazy.compactMap { scroller(in: $0) }.first
    }
    let scrollView = try #require(scroller(in: hosting))
    func wheel(lines: Int32) throws -> NSEvent {
      let cg = try #require(
        CGEvent(
          scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0,
          wheel3: 0))
      return try #require(NSEvent(cgEvent: cg))
    }
    scrollView.scrollWheel(with: try wheel(lines: -4))
    #expect(scrollView.contentView.bounds.origin.x == 0)
    try await Task.sleep(for: .milliseconds(400))
    let raw = try wheel(lines: -4)
    let sideways = try #require(StripWheelView.sideways(from: raw))
    scrollView.scrollWheel(with: sideways)
    try await Task.sleep(for: .milliseconds(400))
    #expect(scrollView.contentView.bounds.origin.x > 0)
    #expect(StripWheelView.sideways(from: sideways) == nil)
  }
}

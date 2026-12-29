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
    list.pickLabel("agent", .click)
    #expect(list.strip.selected == ["agent"])
    #expect(list.labelMenu == nil)
    #expect(list.focus == .input)
  }

  @Test func pickingTheOnlySelectedLabelReturnsToAll() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.select("work")
    list.openLabelMenu()
    list.pickLabel("work", .click)
    #expect(list.strip.selected.isEmpty)
    #expect(list.labelMenu == nil)
  }

  @Test func aMenuPickDuringHashSearchSelectsTheLabelDropsTheTokenAndCloses() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.select("work")
    list.openLabelMenu()
    list.query = "#a one"
    list.pickLabel("agent", .click)
    #expect(list.strip.selected == ["agent"])
    #expect(list.query == "one")
    #expect(list.labelMenu == nil)
  }

  @Test func aCommandPickAddsAndKeepsTheMenuOpen() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.select("agent")
    list.openLabelMenu()
    list.pickLabel("work", .command)
    #expect(list.strip.selected == ["agent", "work"])
    #expect(list.labelMenu != nil)
    #expect(list.focus == .labelMenu)
    list.pickLabel("agent", .command)
    #expect(list.strip.selected == ["work"])
  }

  @Test func aCommandPickDuringHashSearchDropsTheTokenKeepsTheMenuAndHighlightsThePick() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.openLabelMenu()
    list.query = "#w one"
    list.pickLabel("work", .command)
    #expect(list.query == "one")
    #expect(list.labelMenu != nil)
    #expect(list.labelMenu?.highlightedName == "work")
  }

  @Test func anAddPickOnASelectedLabelLeavesTheSelectionUnchanged() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.select("agent")
    list.openLabelMenu()
    list.pickLabel("agent", .add)
    #expect(list.strip.selected == ["agent"])
    #expect(list.labelMenu != nil)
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
    list.pickLabel("home", .command)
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

  @Test func theMenuNeedsALabel() throws {
    let fixture = try ListFixture()
    fixture.model.perform(.openLabelMenu)
    #expect(fixture.model.labelMenu == nil)
    fixture.model.perform(.actionsMenu)
    #expect(!fixture.model.menuItems.contains { $0.id == "filterByLabel" })
  }

  @Test(arguments: [Focus.input, .search, .list])
  func closingTheMenuPutsTheFocusBack(_ origin: Focus) throws {
    let list = try fixture().model
    list.focus = origin
    list.perform(.openLabelMenu)
    #expect(list.focus == .labelMenu)
    list.perform(.labelMenuClose)
    #expect(list.labelMenu == nil)
    #expect(list.focus == origin)
  }

  @Test func pickingMoreFromTheKeyboardAddsAndRemovesTheHighlightedLabel() throws {
    let list = try fixture().model
    list.strip.select("agent")
    list.perform(.openLabelMenu)
    let menu = try #require(list.labelMenu)
    menu.query = "work"
    list.perform(.labelMenuToggle)
    #expect(list.strip.selected == ["agent", "work"])
    #expect(list.labelMenu != nil)
    #expect(menu.highlightedName == "work")
    list.perform(.labelMenuToggle)
    #expect(list.strip.selected == ["agent"])
    #expect(list.labelMenu != nil)
  }

  @Test func theActionsMenuOpensTheLabelFilter() throws {
    let list = try fixture().model
    list.focus = .list
    list.perform(.actionsMenu)
    let row = try #require(list.menuItems.firstIndex { $0.id == "filterByLabel" })
    #expect(list.menuItems[row].title == "Filter by label…")
    #expect(list.menuItems[row].shortcut == "⇧⌘L")
    list.menuHighlight = row
    list.perform(.menuRun)
    #expect(list.focus == .labelMenu)
    list.perform(.labelMenuClose)
    #expect(list.focus == .list)
  }

  @Test func openingFromAnEditSavesTheEditAndOpensTheMenu() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("one", daysAgo: 2, tags: ["agent"])
    try rig.fixture.reload()
    let list = rig.fixture.model
    list.onCommand = { rig.actions.perform($0) }
    EditInPlaceTests.begin(rig, thought)
    #expect(list.focus == .edit)
    list.editText = "one, edited"
    list.openLabelMenu()
    await rig.actions.pending?.value
    #expect(list.labelMenu != nil)
    #expect(list.focus == .labelMenu)
    let stored = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(stored.content == .text("one, edited"))
    list.closeLabelMenu()
    #expect(list.editing == nil)
    #expect(list.focus == .list)
  }

  @Test func aBlankEditSnapsBackAndNoMenuOpens() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("one", daysAgo: 2, tags: ["agent"])
    try rig.fixture.reload()
    let list = rig.fixture.model
    list.onCommand = { rig.actions.perform($0) }
    EditInPlaceTests.begin(rig, thought)
    list.editText = ""
    list.openLabelMenu()
    #expect(list.labelMenu == nil)
    #expect(list.focus == .edit)
    #expect(list.feedback?.text == "A thought can't be empty")
  }

  @Test func aFailedSaveDropsTheMenuAndReturnsToTheEdit() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("one", daysAgo: 2, tags: ["agent"])
    try rig.fixture.reload()
    let list = rig.fixture.model
    list.onCommand = { rig.actions.perform($0) }
    EditInPlaceTests.begin(rig, thought)
    list.editText = "one, edited"
    list.openLabelMenu()
    #expect(list.labelMenu != nil)
    list.finishEdit(.failed("Could not save"), for: thought.file.lastPathComponent)
    #expect(list.labelMenu == nil)
    #expect(list.focus == .edit)
    await rig.actions.pending?.value
  }

  @Test func theMenuFollowsTheStripWhileHashtagsAreInSearch() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.strip.select("home")
    list.strip.hashPrefix = "w"
    list.openLabelMenu()
    let menu = try #require(list.labelMenu)
    #expect(menu.items.map(\.name) == ["work"])
    #expect(menu.items.map(\.isSelected) == [true])
  }

  @Test func theActionsMenuClosesTheLabelMenuAndThePicker() throws {
    let fixture = try fixture()
    let list = fixture.model
    list.openLabelMenu()
    list.perform(.actionsMenu)
    #expect(!list.isLabelMenuOpen)
    #expect(list.isMenuOpen)
    list.perform(.menuClose)
    list.selection = list.visible.map(\.fileName)
    list.perform(.openLabels)
    #expect(list.picker != nil)
    list.perform(.actionsMenu)
    #expect(list.picker == nil)
    #expect(list.isMenuOpen)
    list.perform(.menuClose)
    list.openNameField(.new)
    list.perform(.actionsMenu)
    #expect(list.nameField == nil)
    #expect(list.isMenuOpen)
  }

  @Test func thePinGrowsWithTheDigitsItCanShow() {
    let one = StripPin.width(forHiddenUpTo: 5)
    let two = StripPin.width(forHiddenUpTo: 12)
    let three = StripPin.width(forHiddenUpTo: 128)
    #expect(one < two)
    #expect(two < three)
    #expect(StripPin.width(forHiddenUpTo: 10) == StripPin.width(forHiddenUpTo: 99))
    #expect(abs((three - two) - (two - one)) <= 1)
    let plus = ("+" as NSString).size(
      withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)]
    ).width
    #expect(three >= plus + 3 * (two - one) + 32)
  }

  @Test func aDropUnderThePinIsIgnored() {
    let names = ["a", "b", "c"]
    let frames: [String: CGRect] = [
      "a": CGRect(x: 0, y: 0, width: 50, height: 24),
      "b": CGRect(x: 50, y: 0, width: 50, height: 24),
      "c": CGRect(x: 100, y: 0, width: 50, height: 24),
    ]
    #expect(StripReorder.index(at: 90, frames: frames, names: names, visibleEdge: 120) == 1)
    #expect(StripReorder.index(at: 120, frames: frames, names: names, visibleEdge: 120) == nil)
    #expect(StripReorder.index(at: 130, frames: frames, names: names, visibleEdge: 120) == nil)
    #expect(StripReorder.index(at: 400, frames: frames, names: names, visibleEdge: .infinity) == 2)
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
    #expect(hidden(offset: 0, visible: viewport - StripPin.width(forHiddenUpTo: 5)) == 1)
    #expect(hidden(offset: 0, visible: viewport) == 0)
  }

  @Test func namesWithoutAFrameAreNotCounted() {
    let frames = ["a": CGRect(x: 4, y: 0, width: 60, height: 24)]
    #expect(
      StripOverflow.hiddenCount(frames: frames, names: ["a", "b"], offset: 0, visibleWidth: 100)
        == 0)
  }

  private static func wheel(
    units: CGScrollEventUnit, amount: Int32, phase: Int64 = 0, momentum: Int64 = 0
  ) throws -> NSEvent {
    let cg = try #require(
      CGEvent(
        scrollWheelEvent2Source: nil, units: units, wheelCount: 1, wheel1: amount, wheel2: 0,
        wheel3: 0))
    cg.flags = []
    cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
    return try #require(NSEvent(cgEvent: cg))
  }

  private func stripWindow() -> (NSWindow, NSHostingView<some View>) {
    let strip = LabelStripModel(names: (0..<20).map { "label-number-\($0)" })
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 360, height: 40), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let hosting = NSHostingView(rootView: LabelStrip(strip: strip).frame(width: 360, height: 40))
    window.contentView = hosting
    return (window, hosting)
  }

  private static func scroller(in view: NSView) -> NSScrollView? {
    if let found = view as? NSScrollView { return found }
    return view.subviews.lazy.compactMap { scroller(in: $0) }.first
  }

  private func scrolledOffset(by raw: NSEvent) async throws -> CGFloat {
    let (window, hosting) = stripWindow()
    defer { window.close() }
    let laidOut = await PanelHarness.waitUntil {
      hosting.layoutSubtreeIfNeeded()
      guard let found = Self.scroller(in: hosting), let document = found.documentView else {
        return false
      }
      return document.frame.width > found.contentView.bounds.width
    }
    #expect(laidOut)
    let scrollView = try #require(Self.scroller(in: hosting))
    let sideways = try #require(StripWheelView.sideways(from: raw))
    #expect(StripWheelView.sideways(from: sideways) == nil)
    scrollView.scrollWheel(with: sideways)
    _ = await PanelHarness.waitUntil { scrollView.contentView.bounds.origin.x > 0 }
    return scrollView.contentView.bounds.origin.x
  }

  @Test func aVerticalLineWheelBecomesASidewaysScroll() async throws {
    let offset = try await scrolledOffset(by: Self.wheel(units: .line, amount: -4))
    #expect(offset > 0)
  }

  @Test func aPreciseWheelWithoutAPhaseMovesTheStripByItsPixels() async throws {
    let raw = try Self.wheel(units: .pixel, amount: -40)
    #expect(raw.hasPreciseScrollingDeltas)
    #expect(raw.phase.isEmpty)
    #expect(raw.momentumPhase.isEmpty)
    let offset = try await scrolledOffset(by: raw)
    #expect(abs(offset - 40) <= 1)
  }

  @Test func aGestureOrMomentumPhaseIsLeftAlone() throws {
    let began = try Self.wheel(units: .pixel, amount: -40, phase: 1)
    #expect(!began.phase.isEmpty)
    #expect(StripWheelView.sideways(from: began) == nil)
    let momentum = try Self.wheel(units: .pixel, amount: -40, momentum: 1)
    #expect(!momentum.momentumPhase.isEmpty)
    #expect(StripWheelView.sideways(from: momentum) == nil)
  }
}

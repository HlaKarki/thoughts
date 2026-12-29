import AppKit
import Testing

@testable import Thoughts

@MainActor
@Suite(.serialized, .throwaway)
struct StarAskTests {
  static let sentence = "If you like Thoughts, a star on GitHub helps other people find it."
  static let week = Double(StarAsk.daysNeeded) * 86400

  static func seed(
    _ harness: PanelHarness, count: Int = StarAsk.thoughtsNeeded
  ) throws {
    for number in 1...count {
      try harness.fixture.addText(
        "Thought number \(number)", daysAgo: Double(StarAsk.daysNeeded + count - number),
        tags: number % 3 == 0 ? ["work"] : [])
    }
    try harness.fixture.reload()
    harness.preferences.firstRunDone = true
  }

  static func asks(_ harness: PanelHarness) -> Bool {
    VoiceOver.names(shownBy: harness.hosting).contains(sentence)
  }

  static func reopen(_ harness: PanelHarness) async throws {
    harness.list.panelDidHide()
    try await harness.show()
  }

  static func expectNewestInView(_ harness: PanelHarness, _ step: String) throws {
    let list = try #require(harness.listScroller)
    let newest = try #require(harness.list.visible.last?.fileName)
    let row = try #require(harness.list.hover.frame(of: newest))
    #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) \(step)")
    #expect(
      row.minY >= 0 && row.maxY <= list.contentSize.height,
      "the newest row spans \(row.minY) to \(row.maxY) of \(list.contentSize.height) \(step)")
  }

  @Test func theAskIsDueAtTwentyThoughtsAndAWeekForThreeOpeningsUntilAnswered() throws {
    let now = ListFixture.now
    func due(
      thoughts: Int = StarAsk.thoughtsNeeded, age: TimeInterval = Self.week, openings: Int = 0,
      answered: Bool = false
    ) -> Bool {
      StarAsk(
        thoughts: thoughts, oldest: now.addingTimeInterval(-age), openings: openings,
        answered: answered
      ).isDue(at: now)
    }
    #expect(!due(thoughts: StarAsk.thoughtsNeeded - 1))
    #expect(due())
    #expect(!due(age: Self.week - 1))
    #expect(due(openings: StarAsk.openingsAllowed - 1))
    #expect(!due(openings: StarAsk.openingsAllowed))
    #expect(!due(answered: true))

    let defaults = try Throwaway.defaults()
    let saved = Preferences(defaults: defaults)
    saved.starAskOpenings = StarAsk.openingsAllowed
    saved.starAskAnswered = true
    #expect(Preferences(defaults: defaults).starAskOpenings == StarAsk.openingsAllowed)
    #expect(Preferences(defaults: defaults).starAskAnswered)
  }

  @Test func theAskTakesNoFocusAndLeavesTheNewestThoughtInView() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness)
      try await harness.show()
      #expect(Self.asks(harness))
      #expect(harness.isEditing(harness.inputField))
      try Self.expectNewestInView(harness, "with the ask shown")
      _ = try HoverPanelTests.flatRender(harness, "star-ask-light", appearance: .aqua)
      _ = try HoverPanelTests.flatRender(harness, "star-ask-dark", appearance: .darkAqua)
      let short = try #require(harness.listScroller).contentSize.height
      await harness.press(.up)
      #expect(harness.list.selection == [harness.list.visible.last?.fileName])
      #expect(Self.asks(harness))
      await harness.press(.escape)
      #expect(harness.list.focus == .input)
      VoiceOver.press("No thanks", shownBy: harness.hosting)
      await harness.settle("after No thanks")
      #expect(!Self.asks(harness))
      #expect(harness.isEditing(harness.inputField))
      #expect(try #require(harness.listScroller).contentSize.height > short)
      try Self.expectNewestInView(harness, "after No thanks")
      _ = try HoverPanelTests.flatRender(harness, "star-declined-light", appearance: .aqua)
      _ = try HoverPanelTests.flatRender(harness, "star-declined-dark", appearance: .darkAqua)
    }
  }

  @Test func theTwentiethThoughtBringsNoAskUntilTheNextOpening() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness, count: StarAsk.thoughtsNeeded - 1)
      try await harness.show()
      #expect(!Self.asks(harness))
      await harness.type("the twentieth")
      await harness.press(.returnKey)
      await harness.submitted()
      try harness.fixture.deliver()
      harness.list.now = ListFixture.now
      await harness.settle("after saving")
      #expect(harness.list.entries.count == StarAsk.thoughtsNeeded)
      #expect(!Self.asks(harness))
      try await Self.reopen(harness)
      #expect(Self.asks(harness))
    }
  }

  @Test func nothingIsAskedWhenThePanelOpensOnSomethingElse() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness)
      try await harness.show()
      harness.preferences.starAskOpenings = 0
      let newest = try #require(harness.list.visible.last?.fileName)
      @MainActor func expectNoAsk(_ state: String) async {
        await harness.settle(state)
        harness.starAsk.panelWillShow()
        #expect(!harness.starAsk.isShown, "asked with \(state)")
        #expect(harness.preferences.starAskOpenings == 0, "\(state) used up an opening")
      }
      harness.preferences.firstRunDone = false
      await expectNoAsk("the first run open")
      harness.preferences.firstRunDone = true
      harness.list.query = "number"
      await expectNoAsk("a search")
      harness.list.query = ""
      harness.list.perform(.stepLabel(1))
      #expect(harness.list.strip.isFiltering)
      await expectNoAsk("a selected label")
      harness.list.perform(.stepLabel(-1))
      #expect(!harness.list.strip.isFiltering)
      harness.input.text = "half a thought"
      await expectNoAsk("text in the input")
      harness.input.text = ""
      harness.board.clearContents()
      harness.board.setData(try ListFixture.png(), forType: .png)
      #expect(harness.input.takeImage(from: harness.board))
      #expect(await PanelHarness.waitUntil { harness.input.attachment != nil })
      await expectNoAsk("an attachment")
      harness.input.removeAttachment()
      harness.input.isDropTargeted = true
      await expectNoAsk("a drop")
      harness.input.isDropTargeted = false
      for (command, popup) in [
        (KeyCommand.actionsMenu, "the actions menu"), (.openLabels, "the label picker"),
        (.openLabelMenu, "the label filter"), (.newLabel, "the new label field"),
        (.edit, "an edit"),
      ] {
        harness.list.selection = [newest]
        harness.list.focus = .list
        harness.list.perform(command)
        #expect(
          harness.list.isMenuOpen || harness.list.isPickerOpen || harness.list.isLabelMenuOpen
            || harness.list.isNameOpen || harness.list.editing != nil, "\(popup) never opened")
        await expectNoAsk(popup)
        await harness.press(.escape)
        harness.list.focus = .input
        harness.list.selection = []
      }
      let away = harness.fixture.root.appendingPathComponent("Away")
      try FileManager.default.moveItem(at: harness.fixture.folder, to: away)
      await harness.list.checkStorage()
      #expect(harness.list.storageProblem != nil)
      await expectNoAsk("a storage problem")
      try FileManager.default.moveItem(at: away, to: harness.fixture.folder)
      harness.list.storageRepointed()
      #expect(harness.list.storageProblem == nil)
      await harness.settle("with nothing else going on")
      harness.starAsk.panelWillShow()
      #expect(harness.starAsk.isShown)
      #expect(harness.preferences.starAskOpenings == 1)
    }
  }

  @Test func aSearchEditDropOrImagePutsTheAskAwayUntilTheNextOpening() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness)
      try await harness.show()
      @MainActor func expectLeaves(
        _ state: String, start: () async throws -> Void, end: () async -> Void
      ) async throws {
        harness.preferences.starAskOpenings = 0
        try await Self.reopen(harness)
        #expect(Self.asks(harness), "no ask before \(state)")
        try await start()
        await harness.settle("after starting \(state)")
        #expect(!Self.asks(harness), "the ask stayed during \(state)")
        await end()
        await harness.settle("after ending \(state)")
        #expect(!Self.asks(harness), "the ask came back after \(state)")
      }
      try await expectLeaves("a search") {
        await harness.press(.character("f"), .command)
      } end: {
        await harness.press(.escape)
        #expect(harness.list.focus == .input)
      }
      try await expectLeaves("an edit") {
        await harness.press(.up)
        await harness.press(.returnKey)
        #expect(harness.list.editing != nil)
      } end: {
        await harness.press(.escape)
        #expect(harness.list.editing == nil)
      }
      try await expectLeaves("a drop") {
        harness.input.isDropTargeted = true
      } end: {
        harness.input.isDropTargeted = false
      }
      try await expectLeaves("an image") {
        harness.board.clearContents()
        harness.board.setData(try ListFixture.png(), forType: .png)
        #expect(harness.input.takeImage(from: harness.board))
        #expect(await PanelHarness.waitUntil { harness.input.attachment != nil })
      } end: {
        harness.input.removeAttachment()
      }
    }
  }

  @Test func theAskShowsOnThreeOpeningsAndNeverAfterEitherAnswer() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness)
      try await harness.show()
      #expect(Self.asks(harness), "on opening 1")
      for opening in 2...StarAsk.openingsAllowed {
        try await Self.reopen(harness)
        #expect(Self.asks(harness), "on opening \(opening)")
      }
      try await Self.reopen(harness)
      #expect(!Self.asks(harness), "on the opening after the last")
      for (button, pages) in [("No thanks", []), ("Star on GitHub", [StarAsk.page])] {
        harness.preferences.starAskOpenings = 0
        harness.preferences.starAskAnswered = false
        try await Self.reopen(harness)
        VoiceOver.press(button, shownBy: harness.hosting)
        await harness.settle("after \(button)")
        #expect(!Self.asks(harness), "still asking after \(button)")
        #expect(harness.opener.urls == pages, "\(button) opened \(harness.opener.urls)")
        try await Self.reopen(harness)
        #expect(!Self.asks(harness), "asked again after \(button)")
      }
      #expect(StarAsk.page.absoluteString == "https://github.com/HlaKarki/thoughts")
    }
  }

  @Test func aPanelOpenedByADragSpendsNoOpeningOnTheAsk() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness)
      let away = PanelHarness.offscreenFrame()
      let board = Throwaway.pasteboard()
      var handler: (@MainActor (NSEvent.EventType) -> Void)?
      let monitor = DragSessionMonitor(
        pasteboard: board,
        install: { _, run in
          handler = run
          return "global"
        }, installLocal: { _, _ in nil }, remove: { _ in })
      let visibility = AppVisibilityTests.HiddenApp(hidden: false).visibility
      let controller = PanelController(
        content: NSView(), preferences: harness.preferences,
        screens: { [(frame: away, visible: away)] }, visibility: visibility)
      controller.onWillShow = { harness.starAsk.panelWillShow() }
      var fronted: [NSWindow] = []
      let zone = EdgeDropZone(
        panel: controller, preferences: harness.preferences, monitor: monitor,
        visibility: visibility, orderFront: { fronted.append($0) })
      zone.onTargetChange = { harness.input.isDropTargeted = $0 }
      zone.start()
      handler?(.leftMouseDown)
      board.clearContents()
      board.setString("x", forType: .string)
      handler?(.leftMouseDragged)
      let target = try #require(fronted.first?.contentView as? DropDestinationView)
      target.onEnter()
      #expect(controller.isShown)
      #expect(harness.preferences.starAskOpenings == 0)
      controller.hide()
      handler?(.leftMouseUp)
      monitor.stop()
    }
  }
}

import AppKit
import Testing

@testable import Thoughts

@MainActor
@Suite(.serialized, .throwaway)
struct ListRevealTests {
  static let count = 24
  nonisolated static let slack: CGFloat = 0.5

  static func seed(_ harness: PanelHarness) throws {
    for number in 1...count {
      let age = Double(count + 1 - number)
      if number % 7 == 0 {
        try harness.fixture.addScreenshot(note: "Screenshot \(number)", daysAgo: age)
      } else {
        try harness.fixture.addText(
          "Thought number \(number)", daysAgo: age,
          tags: number % 3 == 0 || number == count ? ["work"] : [])
      }
    }
    try harness.fixture.reload()
  }

  static func selected(_ harness: PanelHarness) throws -> (name: String, frame: CGRect) {
    let name = try #require(harness.list.selection.last)
    return (name, try #require(harness.list.hover.frame(of: name)))
  }

  static func arrowThenDraw(
    _ key: PanelHarness.Key, _ flags: NSEvent.ModifierFlags = [], in harness: PanelHarness
  ) async {
    await harness.press(key, flags)
    await drawAFrame(harness)
    await waitForTheSelectedRow(harness)
  }

  static func waitForTheSelectedRow(_ harness: PanelHarness) async {
    let deadline = ContinuousClock.now + .seconds(1)
    while let name = harness.list.selection.last, harness.list.hover.frame(of: name) == nil,
      ContinuousClock.now < deadline
    {
      try? await Task.sleep(for: .milliseconds(20))
    }
  }

  static func drawAFrame(_ harness: PanelHarness) async {
    let shown = harness.hosting.appearance?.name
    harness.hosting.appearance = NSAppearance(named: shown == .aqua ? .darkAqua : .aqua)
    await harness.settle("after a redraw")
  }

  static func expectReadable(_ harness: PanelHarness, _ step: String) throws {
    let list = try #require(harness.listScroller)
    let row = try selected(harness)
    let names = harness.list.visible.map(\.fileName)
    let fade = row.name == names.last ? 0 : ThoughtListView.fadeHeight
    let limit = list.contentSize.height - fade
    let index = try #require(names.firstIndex(of: row.name))
    #expect(row.frame.minY >= -slack, "row \(index) starts at \(row.frame.minY) \(step)")
    #expect(
      row.frame.maxY <= limit + slack, "row \(index) ends at \(row.frame.maxY) of \(limit) \(step)")
    if row.name == names.first {
      #expect(abs(list.documentVisibleRect.minY) < 1, "\(list.documentVisibleRect.minY) \(step)")
    }
    if row.name == names.last {
      #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) \(step)")
    }
  }

  static func expectStill(_ harness: PanelHarness, at offset: CGFloat, _ step: String) async throws
  {
    try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.2))
    await harness.settle(step)
    let list = try #require(harness.listScroller)
    #expect(list.documentVisibleRect.minY == offset, "the list moved \(step)")
  }

  static func shade(of row: CGRect, below top: CGFloat, harness: PanelHarness, name: String)
    throws -> Double
  {
    let list = try #require(harness.listScroller)
    let origin = list.convert(list.bounds, to: harness.hosting).origin
    let image = try HoverPanelTests.flatRender(harness, name, appearance: .aqua)
    let scale = CGFloat(SnapshotRenderer.scale)
    let color = try #require(
      image.colorAt(
        x: Int((origin.x + row.midX) * scale), y: Int((origin.y + row.minY + top) * scale))?
        .usingColorSpace(.deviceRGB))
    return HoverPanelTests.luminance(
      [color.redComponent, color.greenComponent, color.blueComponent])
  }

  @Test func comingBackDownToTheLastRowRestsWhereThePanelOpensWithNothingFaded() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness)
      try await harness.show()
      let last = try #require(harness.list.visible.last?.fileName)
      let rest = try #require(harness.list.hover.frame(of: last))
      await harness.press(.up)
      for _ in 1...12 { await harness.press(.up) }
      for _ in 1...12 { await harness.press(.down) }
      let row = try Self.selected(harness)
      #expect(row.name == last)
      #expect(row.frame == rest, "the last row moved from \(rest) to \(row.frame)")
      try Self.expectReadable(harness, "after coming back down")
      let top = try Self.shade(
        of: row.frame, below: 3, harness: harness, name: "reveal-last-row")
      let bottom = try Self.shade(
        of: row.frame, below: row.frame.height - 3, harness: harness, name: "reveal-last-row")
      #expect(abs(top - bottom) < 2.0 / 255, "the selection is \(top) on top and \(bottom) below")
    }
  }

  @Test func everyRowTheArrowsReachIsReadable() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness)
      try await harness.show()
      await Self.arrowThenDraw(.up, in: harness)
      for step in 1..<Self.count {
        await Self.arrowThenDraw(.up, in: harness)
        try Self.expectReadable(harness, "after \(step) presses up")
      }
      for step in 1..<Self.count {
        await Self.arrowThenDraw(.down, in: harness)
        try Self.expectReadable(harness, "after \(step) presses down")
      }
      for step in 1...10 {
        await Self.arrowThenDraw(.up, .shift, in: harness)
        try Self.expectReadable(harness, "after \(step) extensions up")
      }
      for step in 1...6 {
        await Self.arrowThenDraw(.down, .shift, in: harness)
        try Self.expectReadable(harness, "after \(step) extensions down")
      }
    }
  }

  @Test func aRowTallerThanTheListShowsItsTopAndStaysThere() async throws {
    try await PanelHarness.run { harness in
      for number in 1...6 {
        try harness.fixture.addText("older \(number)", daysAgo: Double(20 - number))
      }
      let note = Array(repeating: "A long note under a screenshot", count: 4).joined(
        separator: "\n")
      let tall = try harness.fixture.addScreenshot(
        note: note, daysAgo: 8, pixels: (328, 208)
      ).file.lastPathComponent
      for number in 1...6 {
        try harness.fixture.addText("newer \(number)", daysAgo: Double(7 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      harness.panel.setContentSize(NSSize(width: PanelController.width, height: 320))
      await harness.settle("after shrinking the panel")
      let list = try #require(harness.listScroller)
      await harness.press(.up)
      for _ in 1...7 { await harness.press(.up) }
      let above = try Self.selected(harness)
      #expect(above.name != tall)
      await harness.press(.down)
      let row = try Self.selected(harness)
      #expect(row.name == tall)
      #expect(row.frame.height > list.contentSize.height - ThoughtListView.fadeHeight)
      #expect(abs(row.frame.minY) <= 4 + Self.slack, "the tall row starts at \(row.frame.minY)")
      await harness.settle("after reaching the tall row")
      #expect(try Self.selected(harness).frame == row.frame)
    }
  }

  @Test func theHighlightedRowOfALongPopupIsClearOfItsFades() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      for number in 1...20 { harness.list.strip.add("label-\(number)") }
      try await harness.show()
      await harness.press(.up)
      harness.list.perform(.openLabels)
      await harness.settle("after opening the picker")
      let picker = try #require(harness.list.picker)
      let height = CGFloat(PopupMetrics.maxRows) * PopupMetrics.rowHeight
      let scroller = try #require(
        PanelHarness.views(of: NSScrollView.self, in: harness.hosting).first {
          $0.frame.height == height
        })
      let count = picker.items.count
      @MainActor func expectClear(_ step: String) {
        let offset = scroller.documentVisibleRect.minY
        let highlight = picker.highlight
        let top = CGFloat(highlight) * PopupMetrics.rowHeight - offset
        let above = highlight == 0 ? 0 : PopupMetrics.fade
        let below = highlight == count - 1 ? 0 : PopupMetrics.fade
        #expect(top >= above - Self.slack, "row \(highlight) starts at \(top) \(step)")
        #expect(
          top + PopupMetrics.rowHeight <= height - below + Self.slack,
          "row \(highlight) ends at \(top + PopupMetrics.rowHeight) \(step)")
      }
      for step in 1..<count {
        await harness.press(.down)
        expectClear("after \(step) presses down")
      }
      for step in 1..<count {
        await harness.press(.up)
        expectClear("after \(step) presses up")
      }
      #expect(picker.highlight == 0)
      #expect(scroller.documentVisibleRect.minY == 0)
    }
  }

  @Test func aClickSelectsAndNeverScrollsButTheNextArrowStillReveals() async throws {
    try await PanelHarness.run { harness in
      try Self.seed(harness)
      try await harness.show()
      await Self.arrowThenDraw(.up, in: harness)
      for _ in 1...12 { await Self.arrowThenDraw(.up, in: harness) }
      let list = try #require(harness.listScroller)
      let room = list.contentSize.height - ThoughtListView.fadeHeight
      let half = try #require(
        harness.list.visible.map(\.fileName).first {
          guard let frame = harness.list.hover.frame(of: $0) else { return false }
          return frame.maxY > room && frame.minY < list.contentSize.height - 8
        })
      let offset = list.documentVisibleRect.minY
      harness.list.select(half, extend: false)
      try await Self.expectStill(harness, at: offset, "after a click")
      #expect(harness.list.selection == [half])
      harness.list.select(half, extend: false, toggle: true)
      harness.list.select(half, extend: false, toggle: true)
      try await Self.expectStill(harness, at: offset, "after a command click")
      let index = try #require(harness.list.visible.firstIndex { $0.fileName == half })
      harness.list.selection = [harness.list.visible[index - 3].fileName]
      await harness.settle("after moving the anchor")
      harness.list.select(half, extend: true)
      try await Self.expectStill(harness, at: offset, "after a shift click")
      await Self.arrowThenDraw(.down, in: harness)
      try Self.expectReadable(harness, "after an arrow that follows a click")
    }
  }

  @Test func theRowBeingEditedIsClearOfTheFadeAsSoonAsItGrows() async throws {
    try await PanelHarness.run { harness in
      let long = (1...9).map { "line \($0) of a long thought" }.joined(separator: "\n")
      for number in 1...20 {
        try harness.fixture.addText(
          number == 12 ? long : "Thought number \(number)", daysAgo: Double(21 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      await Self.arrowThenDraw(.up, in: harness)
      for _ in 1...19 { await Self.arrowThenDraw(.up, in: harness) }
      for _ in 1...11 { await Self.arrowThenDraw(.down, in: harness) }
      let folded = try Self.selected(harness)
      #expect(folded.name == harness.list.visible[11].fileName)
      let list = try #require(harness.listScroller)
      let room = list.contentSize.height - ThoughtListView.fadeHeight
      #expect(abs(folded.frame.maxY - room) < 1, "the row ends at \(folded.frame.maxY) of \(room)")
      await Self.arrowThenDraw(.returnKey, in: harness)
      let grown = try Self.selected(harness)
      #expect(harness.list.editing?.name == grown.name)
      #expect(grown.frame.height > folded.frame.height + 40)
      try Self.expectReadable(harness, "after the edit began")
      for line in 1...2 {
        await Self.typeALine(harness)
        try Self.expectEditRowClear(harness, "after typing line \(line)")
      }
    }
  }

  @Test func aRowFarAboveOrBelowTheViewIsReadableOnceSelected() async throws {
    try await PanelHarness.run { harness in
      for number in 1...90 {
        try harness.fixture.addText(Self.lines(number % 5 + 1), daysAgo: Double(91 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for index in [10, 80, 3, 60, 0, 45] {
        harness.list.selection = [harness.list.visible[index].fileName]
        harness.list.focus = .list
        await Self.drawAFrame(harness)
        await Self.drawAFrame(harness)
        try Self.expectReadable(harness, "after jumping to row \(index)")
      }
    }
  }

  @Test func theSelectionStaysReadableWhenRowsLeaveOrComeBack() async throws {
    try await PanelHarness.run { harness in
      for number in 1...90 {
        try harness.fixture.addText(
          "Thought number \(number)", daysAgo: Double(91 - number),
          tags: number % 3 == 0 ? ["work"] : [])
      }
      try harness.fixture.reload()
      try await harness.show()
      @MainActor func select(_ index: Int) async throws {
        harness.list.selection = [harness.list.visible[index].fileName]
        harness.list.focus = .list
        await Self.drawAFrame(harness)
        try Self.expectReadable(harness, "after selecting row \(index)")
      }
      try await select(78)
      for _ in 1...4 { await Self.arrowThenDraw(.down, in: harness) }
      let deleted = try Self.selected(harness).name
      await Self.arrowThenDraw(.delete, .command, in: harness)
      await harness.actions.pending?.value
      await Self.drawAFrame(harness)
      #expect(!harness.list.visible.contains { $0.fileName == deleted })
      try Self.expectReadable(harness, "after a delete in the middle")
      for _ in 1...9 { await Self.arrowThenDraw(.up, in: harness) }
      harness.endEventUndoGroup()
      await Self.arrowThenDraw(.character("z"), .command, in: harness)
      await harness.actions.pending?.value
      await Self.drawAFrame(harness)
      #expect(harness.list.selection == [deleted])
      try Self.expectReadable(harness, "after undoing the delete")
      try await select(21)
      for _ in 1...9 { await Self.arrowThenDraw(.down, in: harness) }
      harness.list.perform(.stepLabel(1))
      await Self.drawAFrame(harness)
      #expect(harness.list.visible.count == 30)
      try Self.expectReadable(harness, "after the row left the filter")
    }
  }

  static func editor(_ harness: PanelHarness) throws -> EditTextView {
    try #require(PanelHarness.views(of: EditTextView.self, in: harness.hosting).first)
  }

  static func span(of rect: CGRect, in view: NSView, harness: PanelHarness) throws
    -> ClosedRange<CGFloat>
  {
    let list = try #require(harness.listScroller)
    let shown = list.convert(rect, from: view)
    let top = list.isFlipped ? shown.minY : list.bounds.height - shown.maxY
    return top...(top + shown.height)
  }

  static func expectCaretInView(_ harness: PanelHarness, _ step: String) throws {
    let list = try #require(harness.listScroller)
    let text = try editor(harness)
    let screen = text.firstRect(forCharacterRange: text.selectedRange(), actualRange: nil)
    let caret = text.convert(harness.panel.convertFromScreen(screen), from: nil)
    let shown = try span(of: caret, in: text, harness: harness)
    let limit = list.contentSize.height - (harness.isScrolledToBottom(list) ? 0 : fade)
    #expect(shown.lowerBound >= -slack, "the caret starts at \(shown.lowerBound) \(step)")
    #expect(
      shown.upperBound <= limit + slack, "the caret ends at \(shown.upperBound) of \(limit) \(step)"
    )
  }

  static func expectEditRowClear(_ harness: PanelHarness, _ step: String) throws {
    let list = try #require(harness.listScroller)
    let text = try editor(harness)
    let written = try span(of: text.bounds, in: text, harness: harness)
    let name = try #require(harness.list.editing?.name)
    let row = try #require(harness.list.hover.frame(of: name))
    let limit = list.contentSize.height - (name == harness.list.visible.last?.fileName ? 0 : fade)
    #expect(row.maxY <= limit + slack, "the row ends at \(row.maxY) of \(limit) \(step)")
    #expect(
      written.upperBound <= limit + slack,
      "the text ends at \(written.upperBound) of \(limit) \(step)")
  }

  static var fade: CGFloat { ThoughtListView.fadeHeight }

  static func lines(_ count: Int) -> String {
    (1...count).map { "line \($0) of a long thought" }.joined(separator: "\n")
  }

  static func typeALine(_ harness: PanelHarness) async {
    await harness.press(.returnKey, .shift)
    await harness.type("more")
    await drawAFrame(harness)
  }

  @Test(arguments: [(9, 1), (14, 2)])
  func anEditNearTheBottomEndsAboveTheFade(_ length: Int, _ newer: Int) async throws {
    try await PanelHarness.run { harness in
      for number in 1...20 {
        try harness.fixture.addText(
          number == 20 - newer ? Self.lines(length) : "Thought number \(number)",
          daysAgo: Double(21 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for _ in 0...newer { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      try Self.expectEditRowClear(harness, "after the edit began")
      try Self.expectCaretInView(harness, "after the edit began")
      for line in 1...3 {
        await Self.typeALine(harness)
        try Self.expectEditRowClear(harness, "after typing line \(line)")
        try Self.expectCaretInView(harness, "after typing line \(line)")
      }
    }
  }

  @Test func anEditTallerThanTheListKeepsTheCaretInView() async throws {
    try await PanelHarness.run { harness in
      for number in 1...20 {
        try harness.fixture.addText(
          number == 19 ? Self.lines(40) : "Thought number \(number)", daysAgo: Double(21 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for _ in 1...2 { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      let list = try #require(harness.listScroller)
      #expect(try Self.editor(harness).frame.height > list.contentSize.height)
      try Self.expectCaretInView(harness, "after the edit began")
      await Self.typeALine(harness)
      try Self.expectCaretInView(harness, "after typing at the end")
      for _ in 1...30 { await harness.press(.up) }
      await Self.drawAFrame(harness)
      try Self.expectCaretInView(harness, "after moving the caret up")
      await Self.typeALine(harness)
      try Self.expectCaretInView(harness, "after typing in the middle")
      for _ in 1...30 { await harness.press(.down) }
      await Self.drawAFrame(harness)
      try Self.expectCaretInView(harness, "after moving the caret down")
    }
  }

  @Test(arguments: [(40, 19), (32, 15), (60, 20)])
  func textTypedHighUpInATallEditLandsWhereTheCaretWasPut(_ length: Int, _ position: Int)
    async throws
  {
    try await PanelHarness.run { harness in
      for number in 1...20 {
        try harness.fixture.addText(
          number == position ? Self.lines(length) : "Thought number \(number)",
          daysAgo: Double(21 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for _ in position...20 { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      try Self.expectCaretInView(harness, "after the edit began")
      await harness.press(.up, .command)
      await Self.drawAFrame(harness)
      try Self.expectCaretInView(harness, "after going to the top")
      await harness.type("ABCDEF")
      await Self.drawAFrame(harness)
      #expect(harness.list.editText == "ABCDEF" + Self.lines(length))
      for _ in 1...20 { await harness.press(.down) }
      await Self.drawAFrame(harness)
      try Self.expectCaretInView(harness, "after moving down")
      await harness.type("MIDDLE")
      let lines = harness.list.editText.components(separatedBy: "\n")
      #expect(lines.firstIndex { $0.contains("MIDDLE") } == 20)
      #expect(lines.count == length)
    }
  }

  @Test(arguments: [(27, 19), (32, 19), (40, 19), (40, 20), (60, 10)])
  func aLongPasteKeepsTheEditOpenAndTheCaretInView(_ length: Int, _ position: Int) async throws {
    try await PanelHarness.run { harness in
      for number in 1...20 {
        try harness.fixture.addText("Thought number \(number)", daysAgo: Double(21 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for _ in position...20 { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      let text = try Self.editor(harness)
      text.insertText(Self.lines(length), replacementRange: text.selectedRange())
      for _ in 1...3 { await Self.drawAFrame(harness) }
      try #require(harness.list.editing != nil)
      try Self.expectCaretInView(harness, "after the paste")
      await harness.type("END")
      await Self.drawAFrame(harness)
      #expect(harness.list.editText.hasSuffix("END"))
      try Self.expectCaretInView(harness, "after typing")
    }
  }

  @Test func anEditThatOutgrowsTheListKeepsTheCaretAboveTheFade() async throws {
    try await PanelHarness.run { harness in
      for number in 1...20 {
        try harness.fixture.addText(
          number == 19 ? Self.lines(8) : "Thought number \(number)", daysAgo: Double(21 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for _ in 1...2 { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      for line in 9...34 {
        await Self.typeALine(harness)
        try Self.expectCaretInView(harness, "after typing line \(line)")
      }
      for _ in 1...3 { await harness.press(.up) }
      await Self.drawAFrame(harness)
      try Self.expectCaretInView(harness, "after moving up")
      for _ in 1...3 {
        await harness.press(.down)
        await Self.drawAFrame(harness)
        try Self.expectCaretInView(harness, "after moving down")
      }
    }
  }

  @Test(arguments: [(40, 0), (80, 12), (200, 20)], [PanelHarness.Key.escape, .returnKey])
  func theListIsNeverBlankAfterATallEditEnds(_ shape: (Int, Int), _ key: PanelHarness.Key)
    async throws
  {
    let (length, newer) = shape
    try await PanelHarness.run { harness in
      for number in 1...40 {
        try harness.fixture.addText(
          number == 40 - newer ? Self.lines(length) : "Thought number \(number)",
          daysAgo: Double(41 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for _ in 0...newer { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      await harness.type("more")
      for _ in 1...2 { await Self.drawAFrame(harness) }
      await Self.arrowThenDraw(key, in: harness)
      await harness.actions.pending?.value
      await Self.drawAFrame(harness)
      #expect(harness.list.editing == nil)
      try Self.expectReadable(harness, "after the edit ended")
    }
  }

  @Test(arguments: [(20, 19, 40), (40, 19, 40), (40, 39, 80)])
  func aBigChangeInAnEditNeverLosesTheField(_ count: Int, _ position: Int, _ length: Int)
    async throws
  {
    try await PanelHarness.run { harness in
      for number in 1...count {
        try harness.fixture.addText(
          number == position ? Self.lines(length) : "Thought number \(number)",
          daysAgo: Double(count + 1 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for _ in position...count { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      let text = try Self.editor(harness)
      text.insertText("\n" + Self.lines(40), replacementRange: text.selectedRange())
      await Self.drawAFrame(harness)
      text.undoManager?.undo()
      await Self.drawAFrame(harness)
      text.undoManager?.redo()
      await Self.drawAFrame(harness)
      await harness.type("REDO")
      await Self.drawAFrame(harness)
      #expect(harness.list.editText.contains("REDO"))
      try Self.expectCaretInView(harness, "after the redo")
      text.selectAll(nil)
      text.deleteBackward(nil)
      await Self.drawAFrame(harness)
      await harness.type("HELLO")
      await Self.drawAFrame(harness)
      #expect(harness.list.editText == "HELLO")
      try Self.expectCaretInView(harness, "after the rewrite")
      await Self.arrowThenDraw(.escape, in: harness)
      try Self.expectReadable(harness, "after the edit ended")
    }
  }

  @Test func aWrappedLongEditShowsTheCaretWhileYouTypeAndMove() async throws {
    try await PanelHarness.run { harness in
      let paragraph = String(repeating: "a long sentence that wraps in the panel ", count: 40)
      for number in 1...20 {
        try harness.fixture.addText(
          number == 19 ? paragraph + "\n" + paragraph : "Thought number \(number)",
          daysAgo: Double(21 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      for _ in 1...2 { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      let text = try Self.editor(harness)
      try #require(text.frame.height > text.visibleRect.height)
      try Self.expectCaretInView(harness, "after the edit began")
      await harness.type("END")
      await Self.drawAFrame(harness)
      try Self.expectCaretInView(harness, "after typing at the end")
      for _ in 1...12 { await harness.press(.up) }
      await harness.type("MIDDLE")
      await Self.drawAFrame(harness)
      try Self.expectCaretInView(harness, "after typing in the middle")
      let offset = text.visibleRect.minY
      await Self.drawAFrame(harness)
      #expect(text.visibleRect.minY == offset)
    }
  }

  @Test(arguments: [(CGFloat(320), false), (CGFloat(600), true)])
  func anEditWithAPictureFitsTheListAndDropsThePictureOnlyWhenItMust(
    _ panelHeight: CGFloat, _ keepsPicture: Bool
  ) async throws {
    try await PanelHarness.run { harness in
      for number in 1...20 {
        if number == 19 {
          try harness.fixture.addScreenshot(note: Self.lines(30), daysAgo: 2)
        } else {
          try harness.fixture.addText("Thought number \(number)", daysAgo: Double(21 - number))
        }
      }
      try harness.fixture.reload()
      try await harness.show()
      harness.panel.setContentSize(NSSize(width: PanelController.width, height: panelHeight))
      await harness.settle("after resizing the panel")
      for _ in 1...2 { await Self.arrowThenDraw(.up, in: harness) }
      await Self.arrowThenDraw(.returnKey, in: harness)
      let row = try Self.selected(harness)
      let text = try Self.editor(harness).visibleRect.height
      #expect(row.frame.minY >= -Self.slack, "the row starts at \(row.frame.minY)")
      #expect(text >= 54)
      #expect((row.frame.height - text > ThumbnailLoader.maxSize.height) == keepsPicture)
      try Self.expectEditRowClear(harness, "after the edit began")
      try Self.expectCaretInView(harness, "after the edit began")
      await Self.typeALine(harness)
      try Self.expectEditRowClear(harness, "after typing")
      try Self.expectCaretInView(harness, "after typing")
    }
  }

  @Test func renamingTheActiveLabelLeavesTheListWhereItIs() async throws {
    try await PanelHarness.run { harness in
      for number in 1...40 {
        try harness.fixture.addText(
          "Thought number \(number)", daysAgo: Double(41 - number), tags: ["work"])
      }
      try harness.fixture.reload()
      try await harness.show()
      harness.list.pick("work", .click)
      for _ in 1...3 { await Self.drawAFrame(harness) }
      harness.list.select(try #require(harness.list.visible.first?.fileName), extend: false)
      await Self.drawAFrame(harness)
      let list = try #require(harness.listScroller)
      let content = try #require(list.documentView)
      try #require(content.bounds.height > 2 * list.documentVisibleRect.height)
      #expect(list.documentVisibleRect.maxY == content.bounds.height)
      harness.actions.relabel(.rename(from: "work", to: "job"))
      await harness.actions.pending?.value
      await Self.drawAFrame(harness)
      await Self.drawAFrame(harness)
      #expect(harness.list.strip.selected == ["job"])
      #expect(list.documentVisibleRect.maxY == content.bounds.height)
    }
  }

  @Test func theSelectedRowIsInViewWhenAnEmptyFilterEnds() async throws {
    try await PanelHarness.run { harness in
      try Self.seedRare(harness)
      harness.list.strip.add("empty")
      try await harness.show()
      await harness.press(.up)
      let oldest = try #require(harness.list.visible.first?.fileName)
      harness.list.selection = [oldest]
      await Self.drawAFrame(harness)
      harness.list.openLabelMenu()
      harness.list.labelMenu?.query = "empty"
      harness.list.perform(.labelMenuToggle)
      await Self.drawAFrame(harness)
      #expect(harness.list.visible.isEmpty)
      harness.list.perform(.labelMenuToggle)
      await Self.drawAFrame(harness)
      harness.list.perform(.labelMenuClose)
      await Self.drawAFrame(harness)
      await Self.drawAFrame(harness)
      await Self.waitForTheSelectedRow(harness)
      #expect(harness.list.selection == [oldest])
      try Self.expectReadable(harness, "after the empty filter ended")
    }
  }

  @Test(arguments: [110, 120, 130, 140, 150])
  func theSelectedRowIsInViewWhenAnEmptyFilterEndsRightAway(_ pause: Int) async throws {
    try await PanelHarness.run { harness in
      try Self.seedRare(harness)
      harness.list.strip.add("empty")
      try await harness.show()
      await harness.press(.up)
      let oldest = try #require(harness.list.visible.first?.fileName)
      harness.list.selection = [oldest]
      await Self.drawAFrame(harness)
      harness.list.openLabelMenu()
      harness.list.labelMenu?.query = "empty"
      harness.list.perform(.labelMenuToggle)
      try await Task.sleep(for: .milliseconds(pause))
      #expect(harness.list.visible.isEmpty)
      harness.list.perform(.labelMenuToggle)
      await Self.drawAFrame(harness)
      await Self.waitForTheSelectedRow(harness)
      #expect(harness.list.selection == [oldest])
      try Self.expectReadable(harness, "\(pause) ms after the filter emptied the list")
    }
  }

  static func seedRare(_ harness: PanelHarness) throws {
    for number in 1...40 {
      try harness.fixture.addText(
        number == 3 ? "needle in the list" : "Thought number \(number)",
        daysAgo: Double(41 - number), tags: number == 3 || number == 4 ? ["rare"] : [])
    }
    try harness.fixture.reload()
  }

  @Test(arguments: [false, true])
  func theSelectedRowStaysInViewWhenTheFilterOrSearchChanges(_ clicked: Bool) async throws {
    try await PanelHarness.run { harness in
      try Self.seedRare(harness)
      try await harness.show()
      @MainActor func selectOldest(_ step: String) async throws {
        let oldest = try #require(harness.list.visible.first?.fileName)
        if clicked {
          harness.list.select(oldest, extend: false)
        } else {
          harness.list.selection = [oldest]
          harness.list.focus = .list
        }
        await Self.drawAFrame(harness)
      }
      @MainActor func expectKept(_ name: String, _ step: String) async throws {
        await Self.drawAFrame(harness)
        await Self.drawAFrame(harness)
        #expect(harness.list.selection == [name], "\(step)")
        try Self.expectReadable(harness, step)
      }
      harness.list.pick("rare", .click)
      await Self.drawAFrame(harness)
      try await selectOldest("under the label")
      let third = try #require(harness.list.selection.last)
      harness.list.pick(nil, .click)
      try await expectKept(third, "after All")
      harness.list.query = "needle"
      try await expectKept(third, "after a search")
      harness.list.query = ""
      try await expectKept(third, "after clearing the search")
    }
  }

  @Test func aFileChangeLeavesAListThatWasScrolledAwayWhereItIs() async throws {
    try await PanelHarness.run { harness in
      try Self.seedRare(harness)
      try await harness.show()
      harness.list.query = "label:rare"
      await Self.drawAFrame(harness)
      harness.list.query = ""
      await Self.drawAFrame(harness)
      for _ in 1...30 { await Self.arrowThenDraw(.up, in: harness) }
      let chosen = try Self.selected(harness)
      let list = try #require(harness.listScroller)
      let bottom = try #require(list.documentView).bounds.height - list.contentSize.height
      list.contentView.scroll(to: NSPoint(x: 0, y: bottom))
      list.reflectScrolledClipView(list.contentView)
      await Self.drawAFrame(harness)
      let offset = list.documentVisibleRect.minY
      #expect(offset == bottom, "the scroll did not hold")
      let newest = try #require(harness.list.visible.last?.thought)
      try harness.fixture.retag(newest, to: ["rare"])
      try harness.fixture.deliver()
      await Self.drawAFrame(harness)
      #expect(harness.list.selection == [chosen.name])
      #expect(
        list.documentVisibleRect.maxY >= (list.documentView?.bounds.height ?? 0) - 1,
        "a file change scrolled the list to \(list.documentVisibleRect.minY) from \(offset)")
    }
  }

  static func holdCommand(_ down: Bool, _ harness: PanelHarness) async throws {
    let event = try #require(
      NSEvent.keyEvent(
        with: .flagsChanged, location: .zero, modifierFlags: down ? .command : [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: harness.panel.windowNumber, context: nil, characters: "",
        charactersIgnoringModifiers: "", isARepeat: false, keyCode: 55))
    NSApp.postEvent(event, atStart: false)
    try await Task.sleep(for: .milliseconds(100))
    #expect(NSApp.currentEvent?.modifierFlags.contains(.command) == down)
  }

  @Test(arguments: [KeyCommand.openLabels, .openLabelMenu])
  func aCommandClickInALongPopupNeverScrollsIt(_ opening: KeyCommand) async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      for number in 1...12 { harness.list.strip.add("label-\(number + 10)") }
      try await harness.show()
      await harness.press(.up)
      harness.list.perform(opening)
      await harness.settle("after opening the popup")
      let height = CGFloat(PopupMetrics.maxRows) * PopupMetrics.rowHeight
      let scroller = try #require(
        PanelHarness.views(of: NSScrollView.self, in: harness.hosting).first {
          $0.frame.height == height
        })
      let eighth = "label-\(PopupMetrics.maxRows + 10)"
      try await Self.holdCommand(true, harness)
      VoiceOver.press(
        eighth, inside: opening == .openLabels ? "Labels" : "Label filter", shownBy: harness.hosting
      )
      try await Self.holdCommand(false, harness)
      await harness.settle("after the command click")
      let highlight = harness.list.picker?.highlight ?? harness.list.labelMenu?.highlight
      #expect(highlight == PopupMetrics.maxRows - 1, "the click landed on \(highlight ?? -1)")
      #expect(
        scroller.documentVisibleRect.minY == 0,
        "the click scrolled the popup to \(scroller.documentVisibleRect.minY)")
      await harness.press(.down)
      #expect(scroller.documentVisibleRect.minY > PopupMetrics.rowHeight)
    }
  }
}

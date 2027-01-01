import AppKit
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.serialized, .throwaway)
struct PanelReportTests {
  @Test func commandXCutsTheSelectedThoughtAndCommandZPutsItBack() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two", "three"])
      try await harness.show()
      await harness.press(.up)
      let newest = try #require(harness.list.visible.last?.fileName)
      #expect(harness.list.selection == [newest])
      await harness.press(.character("x"), .command)
      await harness.actions.pending?.value
      #expect(harness.board.string(forType: .string) == "three")
      #expect(harness.trash.all.map(\.lastPathComponent) == [newest])
      await harness.press(.character("z"), .command)
      try harness.fixture.reload()
      #expect(harness.list.visible.map(\.fileName).last == newest)
    }
  }

  @Test func theLabelFilterWorksFromTheKeyboard() async throws {
    try await PanelHarness.run { harness in
      try harness.fixture.addText("one", daysAgo: 2, tags: ["agent"])
      try harness.fixture.addText("two", daysAgo: 1, tags: ["work"])
      try harness.fixture.reload()
      try await harness.show()
      let names = harness.list.strip.names
      await harness.press(.character("l"), [.command, .shift])
      #expect(harness.list.focus == .labelMenu)
      #expect(harness.isEditing(harness.field(LabelMenuTextField.self)))
      await harness.press(.returnKey, .command)
      #expect(harness.list.strip.selected == [names[0]])
      await harness.press(.down)
      await harness.press(.returnKey, .command)
      #expect(harness.list.strip.selected == names)
      #expect(harness.list.isLabelMenuOpen)
      await harness.press(.character("l"), [.command, .shift])
      #expect(!harness.list.isLabelMenuOpen)
      #expect(harness.isEditing(harness.inputField))
      await harness.press(.up)
      let selection = harness.list.selection
      await harness.press(.character("l"), [.command, .shift])
      await harness.press(.escape)
      #expect(harness.list.focus == .list)
      #expect(harness.list.selection == selection)
    }
  }

  @Test(arguments: [
    (["work", "home", "idea"], false),
    (["errands", "reading list", "weekend", "work", "home projects", "ideas", "travel"], true),
  ])
  func theLabelMenuHangsFromAllUnlessSomeLabelsAreOutOfView(_ labels: [String], _ hidden: Bool)
    async throws
  {
    try await PanelHarness.run { harness in
      try harness.fixture.addText("one", daysAgo: 1, tags: labels)
      try harness.fixture.reload()
      try await harness.show()
      await harness.press(.character("l"), [.command, .shift])
      let field = try #require(harness.field(LabelMenuTextField.self))
      let frame = field.convert(field.bounds, to: harness.hosting)
      let half = harness.hosting.bounds.midX
      if hidden {
        #expect(frame.maxX > half * 1.8, "the menu left the +N button")
      } else {
        #expect(frame.minX < half * 0.4, "the menu is not under All")
      }
    }
  }

  @Test func commandASelectsEveryThoughtInTheList() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two", "three"])
      try await harness.show()
      await harness.press(.character("a"), .command)
      #expect(harness.list.selection.isEmpty)
      await harness.press(.up)
      await harness.press(.character("a"), .command)
      #expect(harness.list.selection == harness.list.visible.map(\.fileName))
      #expect(harness.list.focus == .list)
    }
  }

  @Test func arrowKeysInTheActionsMenuMoveItsHighlightAndKeepTheSelection() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two", "three"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.up)
      let middle = try #require(harness.list.visible.dropFirst().first?.fileName)
      #expect(harness.list.selection == [middle])
      await harness.press(.character("k"), .command)
      #expect(harness.list.isMenuOpen)
      #expect(harness.list.focus == .menu)
      #expect(harness.isEditing(harness.field(MenuTextField.self)))
      await harness.press(.down)
      #expect(harness.list.isMenuOpen)
      #expect(harness.list.menuHighlight == 1)
      #expect(harness.list.selection == [middle])
      await harness.press(.up)
      #expect(harness.list.isMenuOpen)
      #expect(harness.list.menuHighlight == 0)
      #expect(harness.list.selection == [middle])
    }
  }

  enum Row: String, Sendable {
    case newest
    case oldest
  }

  @Test(arguments: [
    (Row.newest, Focus.menu), (.newest, .list), (.newest, .search), (.oldest, .menu),
  ])
  func upFiveTimesInTheMenuKeepsItOpenAndTheSelection(_ row: Row, _ held: Focus) async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two", "three"])
      try await harness.show()
      await harness.press(.up)
      if row == .oldest {
        await harness.press(.up)
        await harness.press(.up)
      }
      let names = harness.list.visible.map(\.fileName)
      let selected = try #require(row == .newest ? names.last : names.first)
      #expect(harness.list.selection == [selected])
      await harness.press(.character("k"), .command)
      #expect(harness.list.focus == .menu)
      harness.list.focus = held
      await harness.settle("after \(held) took focus")
      #expect(harness.list.menuHighlight == 0)
      for _ in 0..<5 { await harness.press(.up) }
      #expect(harness.list.isMenuOpen)
      #expect(harness.list.menuHighlight == 0)
      #expect(harness.list.selection == [selected])
    }
  }

  @Test func theOpenMenuTakesItsKeysWhileTheSearchFieldHoldsFocus() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two", "three"])
      try await harness.show()
      await harness.press(.up)
      let selected = harness.list.selection
      await harness.press(.character("k"), .command)
      harness.list.focus = .search
      await harness.settle("after search took focus")
      #expect(harness.isEditing(harness.field(SearchTextField.self)))
      await harness.press(.down)
      #expect(harness.list.menuHighlight == 1)
      await harness.press(.up)
      #expect(harness.list.menuHighlight == 0)
      #expect(harness.list.isMenuOpen)
      #expect(harness.list.selection == selected)
      await harness.press(.character("k"), .command)
      #expect(!harness.list.isMenuOpen)
      #expect(harness.list.selection == selected)
      #expect(harness.list.query == "")
    }
  }

  @Test func aFieldTakingFocusWhileTheMenuIsOpenGivesItBackToTheMenuField() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      await harness.press(.up)
      let selected = harness.list.selection
      await harness.press(.character("k"), .command)
      let search = try #require(harness.field(SearchTextField.self))
      #expect(harness.panel.makeFirstResponder(search))
      await harness.settle("after the search field took focus")
      #expect(harness.list.focus == .menu)
      #expect(!harness.isEditing(search))
      #expect(harness.isEditing(harness.field(MenuTextField.self)))
      await harness.type("edit")
      #expect(harness.list.menuQuery == "edit")
      #expect(harness.list.query == "")
      #expect(harness.list.selection == selected)
      await harness.press(.escape)
      #expect(!harness.list.isMenuOpen)
      #expect(harness.list.focus == .list)
      #expect(harness.hideRequests == 0)
    }
  }

  @Test func tabAndShiftTabWithTheMenuOpenKeepTheMenuFieldTyping() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      await harness.press(.up)
      let selected = harness.list.selection
      await harness.press(.character("k"), .command)
      await harness.press(.tab)
      await harness.press(.tab, .shift)
      await harness.type("edit")
      #expect(harness.list.isMenuOpen)
      #expect(harness.list.focus == .menu)
      #expect(harness.list.menuQuery == "edit")
      #expect(harness.list.query == "")
      #expect(harness.list.selection == selected)
      #expect(harness.isEditing(harness.field(MenuTextField.self)))
      #expect(!harness.isEditing(harness.field(SearchTextField.self)))
      #expect(!harness.isEditing(harness.inputField))
    }
  }

  @Test func typingWithTheMenuOpenFiltersItsSearchField() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.character("k"), .command)
      await harness.type("edit")
      #expect(harness.list.menuQuery == "edit")
      #expect(harness.list.query == "")
      #expect(harness.firstResponderText == "edit")
      #expect(harness.list.menuItems.map(\.command) == [.edit])
      #expect(harness.panel.firstResponder is PasteFieldEditor)
      await harness.press(.returnKey, .shift)
      #expect(harness.list.isMenuOpen)
      #expect(harness.list.menuQuery == "edit")
      #expect((harness.panel.firstResponder as? NSTextView)?.selectedRange().length == 0)
      await harness.press(.character("z"), .command)
      #expect(harness.list.menuQuery == "")
      #expect(harness.list.isMenuOpen)
      await harness.press(.character("z"), [.command, .shift])
      #expect(harness.list.menuQuery == "edit")
      await harness.press(.returnKey)
      #expect(!harness.list.isMenuOpen)
      #expect(harness.list.focus == .edit)
      #expect(harness.list.editText == "two")
    }
  }

  @Test func shiftReturnInTheInputAddsALineAtTheCaretAndAddsNothing() async throws {
    try await PanelHarness.run { harness in
      try await harness.show()
      await harness.type("onetwo")
      let editor = try #require(harness.panel.firstResponder as? NSTextView)
      editor.setSelectedRange(NSRange(location: 3, length: 0))
      await harness.press(.returnKey, .shift)
      #expect(harness.input.text == "one\ntwo")
      #expect(harness.firstResponderText == "one\ntwo")
      #expect(editor.selectedRange() == NSRange(location: 4, length: 0))
      #expect(harness.isEditing(harness.inputField))
      await harness.submitted()
      #expect(try harness.storedTexts.isEmpty)
    }
  }

  @Test func returnAddsTheThoughtWithItsLineBreaks() async throws {
    try await PanelHarness.run { harness in
      try await harness.show()
      await harness.type("one")
      await harness.press(.returnKey, .shift)
      await harness.type("two")
      await harness.press(.returnKey)
      await harness.submitted()
      #expect(try harness.storedTexts == ["one\ntwo"])
      #expect(harness.input.text == "")
      #expect(harness.firstResponderText == "")
    }
  }

  @Test func theInputGrowsALineAtATimeUpToFiveAndTheListGivesUpTheSpace() async throws {
    try await PanelHarness.run { harness in
      try harness.seed((1...40).map { "thought \($0)" })
      try await harness.show()
      let field = try #require(harness.inputField)
      let list = try #require(harness.listScroller)
      let panel = harness.panel.frame
      let fieldStart = field.convert(field.bounds, to: nil)
      let listStart = list.convert(list.bounds, to: nil)
      let line = InputField.lineHeight
      #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) after the show")
      await harness.type("a")
      for lines in 2...7 {
        await harness.press(.returnKey, .shift)
        await harness.type("a")
        let shown = CGFloat(min(lines, InputField.maxLines))
        let fieldNow = field.convert(field.bounds, to: nil)
        let listNow = list.convert(list.bounds, to: nil)
        #expect(harness.panel.frame == panel)
        #expect(fieldNow.minY == fieldStart.minY, "the input moved at \(lines) lines")
        #expect(fieldNow.height == fieldStart.height + (shown - 1) * line, "at \(lines) lines")
        #expect(listNow.maxY == listStart.maxY, "the list top moved at \(lines) lines")
        #expect(listNow.minY == listStart.minY + (shown - 1) * line, "at \(lines) lines")
        #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) at \(lines) lines")
        #expect(harness.caretIsVisible(), "the caret is out of view at \(lines) lines")
      }
      #expect(harness.input.text == Array(repeating: "a", count: 7).joined(separator: "\n"))
      await harness.press(.returnKey)
      await harness.submitted()
      await harness.settle("after the add")
      #expect(field.convert(field.bounds, to: nil) == fieldStart)
      #expect(list.convert(list.bounds, to: nil) == listStart)
    }
  }

  @Test(arguments: [false, true])
  func thePanelOpensWithTheNewestThoughtInView(labelled: Bool) async throws {
    try await PanelHarness.run { harness in
      for number in 1...40 {
        try harness.fixture.addText(
          "thought \(number)", daysAgo: Double(41 - number),
          tags: labelled ? ["label\(number % 4)"] : [])
      }
      try harness.fixture.reload()
      try await harness.show()
      let list = try #require(harness.listScroller)
      #expect(harness.list.strip.isShown == labelled)
      #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list))")
    }
  }

  @Test func theListKeepsItsBottomWhenTheNewestThoughtGrowsInPlace() async throws {
    try await PanelHarness.run { harness in
      try harness.fixture.addText("older", daysAgo: 50, tags: ["work"])
      var newest: Thought?
      for number in 1...40 {
        newest = try harness.fixture.addText("thought \(number)", daysAgo: Double(41 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      let list = try #require(harness.listScroller)
      let viewport = list.contentSize.height
      let rows = try #require(list.documentView).bounds.height
      #expect(harness.list.strip.isShown)
      #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) after the show")
      try harness.fixture.retag(try #require(newest), to: ["work"])
      try harness.fixture.reload()
      await harness.settle("after the retag")
      #expect(list.contentSize.height == viewport)
      #expect(try #require(list.documentView).bounds.height > rows)
      #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) after the retag")
    }
  }

  enum Arrival: CaseIterable {
    case typed
    case typedWithLabel
    case external
    case externalWithLabel
    case externalImage
  }

  @Test(arguments: Arrival.allCases)
  func aNewThoughtLandsWithItsWholeRowInView(_ arrival: Arrival) async throws {
    try await PanelHarness.run { harness in
      try harness.fixture.addText("older", daysAgo: 50, tags: ["work"])
      for number in 1...40 {
        try harness.fixture.addText("thought \(number)", daysAgo: Double(41 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      let list = try #require(harness.listScroller)
      #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) after the show")
      switch arrival {
      case .typed, .typedWithLabel:
        if arrival == .typedWithLabel { harness.input.pick("work") }
        await harness.type("the newest")
        await harness.press(.returnKey)
        await harness.submitted()
        try harness.fixture.deliver()
      case .external, .externalWithLabel:
        try harness.fixture.addText(
          "the newest", daysAgo: 0, tags: arrival == .externalWithLabel ? ["work"] : [])
        try harness.fixture.deliver()
      case .externalImage:
        try harness.fixture.addScreenshot(note: "", daysAgo: 0)
        try harness.fixture.deliver()
      }
      await harness.settle("after the add")
      #expect(harness.list.visible.count == 42)
      #expect(harness.list.addedCount == 1)
      #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) after the add")
    }
  }

  @Test func aNewThoughtBringsAListScrolledUpBackToItsBottom() async throws {
    try await PanelHarness.run { harness in
      for number in 1...40 {
        try harness.fixture.addText("thought \(number)", daysAgo: Double(41 - number))
      }
      try harness.fixture.reload()
      try await harness.show()
      let list = try #require(harness.listScroller)
      let document = try #require(list.documentView)
      let top =
        document.isFlipped ? document.bounds.minY : document.bounds.maxY - list.contentSize.height
      list.contentView.scroll(to: NSPoint(x: 0, y: top))
      list.reflectScrolledClipView(list.contentView)
      await harness.settle("after scrolling up")
      #expect(try #require(harness.bottomGap(of: list)) > 400, "\(harness.scrollReport(list))")
      try harness.fixture.addText("the newest", daysAgo: 0, tags: ["work"])
      try harness.fixture.deliver()
      await harness.settle("after the add")
      #expect(harness.isScrolledToBottom(list), "\(harness.scrollReport(list)) after the add")
    }
  }

  @Test func theFirstSummonOfAPanelNeverLaidOutFocusesTheInput() async throws {
    try await PanelHarness.run(laidOut: false) { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      #expect(harness.list.focus == .input)
      #expect(harness.isEditing(harness.inputField))
      await harness.type("hi")
      #expect(harness.input.text == "hi")
      #expect(harness.list.query == "")
    }
  }

  @Test(arguments: [Focus.input, .list])
  func anAccessibilityFocusMoveToSearchMovesTheModelsFocus(_ held: Focus) async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      if held == .list { await harness.press(.up) }
      #expect(harness.list.focus == held)
      let search = try #require(harness.field(SearchTextField.self))
      search.setAccessibilityFocused(true)
      await harness.settle("after an accessibility focus move to search")
      #expect(harness.list.focus == .search)
      #expect(harness.isEditing(search))
      #expect(!harness.isEditing(harness.inputField))
      await harness.type("x")
      #expect(harness.list.query == "x")
      #expect(harness.input.text == "")
    }
  }

  @Test func theActionsMenuStaysAboveAGrownInput() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      let field = try #require(harness.inputField)
      await harness.press(.up)
      await harness.press(.character("k"), .command)
      let menu = try #require(harness.field(MenuTextField.self))
      let gap = menu.convert(menu.bounds, to: nil).minY - field.convert(field.bounds, to: nil).maxY
      await harness.press(.escape)
      await harness.press(.escape)
      #expect(harness.list.focus == .input)
      await harness.type("a")
      await harness.press(.returnKey, .shift)
      await harness.type("b")
      await harness.press(.returnKey, .shift)
      await harness.type("c")
      await harness.press(.character("f"), .command)
      await harness.press(.down)
      await harness.press(.character("k"), .command)
      #expect(harness.list.isMenuOpen)
      #expect(harness.input.text == "a\nb\nc")
      let grown = try #require(harness.field(MenuTextField.self))
      let fieldTop = field.convert(field.bounds, to: nil).maxY
      #expect(grown.convert(grown.bounds, to: nil).minY - fieldTop == gap)
    }
  }

  @Test(arguments: [NSEvent.ModifierFlags(), .shift])
  func returnInSearchMovesToTheFirstResultLikeDown(_ flags: NSEvent.ModifierFlags) async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["apple", "apricot", "beta"])
      try await harness.show()
      await harness.press(.character("f"), .command)
      await harness.type("zz")
      #expect(harness.list.visible.isEmpty)
      await harness.press(.returnKey, flags)
      #expect(harness.list.focus == .search)
      #expect(harness.list.query == "zz")
      #expect(harness.isEditing(harness.field(SearchTextField.self)))
      let editor = try #require(harness.panel.firstResponder as? NSTextView)
      #expect(editor.string == "zz")
      #expect(editor.selectedRange() == NSRange(location: 2, length: 0))
      editor.setSelectedRange(NSRange(location: 0, length: 2))
      await harness.press(.delete)
      await harness.type("ap")
      #expect(harness.list.visible.count == 2)
      await harness.press(.returnKey, flags)
      #expect(harness.list.focus == .list)
      #expect(harness.list.selection == [try #require(harness.list.visible.first?.fileName)])
      #expect(harness.list.query == "ap")
    }
  }

  @Test func shiftReturnAndReturnInAnOpenEditAddALineThenSave() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["first"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.returnKey)
      #expect(harness.list.focus == .edit)
      await harness.press(.returnKey, .shift)
      await harness.type("two")
      #expect(harness.list.editText == "first\ntwo")
      await harness.press(.returnKey)
      await harness.actions.pending?.value
      #expect(harness.list.editing == nil)
      #expect(try harness.storedTexts == ["first\ntwo"])
    }
  }

  @Test func commandZUndoesTypingInTheInput() async throws {
    try await PanelHarness.run { harness in
      try await harness.show()
      await harness.type("hello")
      await harness.press(.character("z"), .command)
      #expect(harness.input.text == "")
      #expect(harness.firstResponderText == "")
      #expect(harness.list.feedback?.text != "Nothing to undo")
      await harness.press(.returnKey)
      await harness.submitted()
      #expect(try harness.storedTexts.isEmpty)
    }
  }

  @Test func commandShiftZRedoesTypingInTheInput() async throws {
    try await PanelHarness.run { harness in
      try await harness.show()
      await harness.type("hello")
      await harness.press(.character("z"), .command)
      await harness.press(.character("z"), [.command, .shift])
      #expect(harness.input.text == "hello")
      #expect(harness.firstResponderText == "hello")
      await harness.press(.returnKey)
      await harness.submitted()
      #expect(try harness.storedTexts == ["hello"])
    }
  }

  @Test func commandZAfterAnAddLeavesTheInputEmptyAndTheThoughtSaved() async throws {
    try await PanelHarness.run { harness in
      try await harness.show()
      await harness.type("hello")
      harness.endEventUndoGroup()
      await harness.press(.returnKey)
      await harness.submitted()
      await harness.settle("after the add")
      await harness.press(.character("z"), .command)
      #expect(harness.input.text == "")
      #expect(harness.firstResponderText == "")
      #expect(harness.list.feedback?.text == "Nothing to undo")
      #expect(try harness.storedTexts == ["hello"])
      await harness.type("abc")
      await harness.press(.character("z"), .command)
      #expect(harness.input.text == "")
      #expect(try harness.storedTexts == ["hello"])
    }
  }

  @Test func commandZUndoesTypingInSearch() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["alpha", "beta"])
      try await harness.show()
      await harness.press(.character("f"), .command)
      #expect(harness.list.focus == .search)
      await harness.type("al")
      #expect(harness.list.query == "al")
      #expect(harness.list.visible.count == 1)
      await harness.press(.character("z"), .command)
      #expect(harness.list.query == "")
      #expect(harness.firstResponderText == "")
      #expect(harness.list.feedback?.text != "Nothing to undo")
      #expect(harness.list.visible.count == 2)
      await harness.press(.character("z"), [.command, .shift])
      #expect(harness.list.query == "al")
      #expect(harness.list.visible.count == 1)
    }
  }

  @Test func undoInOneFieldNeverReachesTheTextOfAnother() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["alpha", "beta"])
      try await harness.show()
      await harness.type("hello")
      await harness.press(.character("f"), .command)
      #expect(harness.input.text == "hello")
      await harness.type("al")
      #expect(harness.list.query == "al")
      #expect(harness.input.text == "hello")
      await harness.press(.character("z"), .command)
      #expect(harness.list.query == "")
      await harness.press(.character("z"), .command)
      #expect(harness.list.feedback?.text == "Nothing to undo")
      #expect(harness.list.query == "")
      #expect(harness.firstResponderText == "")
      #expect(harness.input.text == "hello")
      #expect(harness.inputField?.stringValue == "hello")
      await harness.press(.character("z"), [.command, .shift])
      #expect(harness.list.query == "al")
    }
  }

  @Test func commandZUndoesTypingInAnOpenEdit() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["first"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.returnKey)
      #expect(harness.list.focus == .edit)
      await harness.type("x")
      #expect(harness.list.editText == "firstx")
      await harness.press(.character("z"), .command)
      #expect(harness.list.editText == "first")
    }
  }

  @Test func commandZUndoesTypingInAnEditAfterItsLabelMenu() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["first"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.returnKey)
      await harness.type("x")
      await harness.press(.character("l"), .command)
      #expect(harness.list.focus == .picker)
      await harness.press(.escape)
      #expect(harness.list.focus == .edit)
      #expect(harness.list.editText == "firstx")
      await harness.press(.character("z"), .command)
      #expect(harness.list.editText == "first")
    }
  }

  @Test func commandZGoesBackThroughSavedEditsOneByOne() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one"])
      try await harness.show()
      await harness.press(.up)
      for addition in ["a", "b"] {
        await harness.press(.returnKey)
        await harness.type(addition)
        harness.endEventUndoGroup()
        await harness.press(.returnKey)
        await harness.actions.pending?.value
        await harness.settle()
        harness.endEventUndoGroup()
      }
      #expect(try harness.storedTexts == ["oneab"])
      try #require(
        harness.panel.sharedUndoManager.undoCount == 2, "typing from a closed edit stayed undoable")
      await harness.press(.character("z"), .command)
      #expect(try harness.storedTexts == ["onea"])
      await harness.press(.character("z"), .command)
      #expect(try harness.storedTexts == ["one"])
      await harness.press(.character("z"), .command)
      #expect(harness.list.feedback?.text == "Nothing to undo")
      await harness.press(.character("z"), [.command, .shift])
      #expect(try harness.storedTexts == ["onea"])
      await harness.press(.character("z"), [.command, .shift])
      #expect(try harness.storedTexts == ["oneab"])
    }
  }

  @Test(arguments: [false, true])
  func commandZAfterACancelledEditBringsBackADeletedThought(whenItsTextWasCleared: Bool)
    async throws
  {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.delete, .command)
      await harness.actions.pending?.value
      await harness.settle()
      #expect(try harness.storedTexts == ["one"])
      harness.endEventUndoGroup()
      await harness.press(.returnKey)
      #expect(harness.list.focus == .edit)
      if whenItsTextWasCleared {
        for _ in "one" { await harness.press(.delete) }
      } else {
        await harness.type("x")
      }
      #expect(harness.list.editText == (whenItsTextWasCleared ? "" : "onex"))
      harness.endEventUndoGroup()
      await harness.press(.escape)
      #expect(harness.list.editing == nil)
      harness.endEventUndoGroup()
      try #require(
        harness.panel.sharedUndoManager.undoCount == 1, "typing from a closed edit stayed undoable")
      await harness.press(.character("z"), .command)
      await harness.actions.pending?.value
      #expect(try harness.storedTexts.sorted() == ["one", "two"])
    }
  }

  @Test func anEditThatEndsUnderItsLabelMenuLeavesNoTypingToUndo() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      let newest = try #require(
        try harness.fixture.store.entries().compactMap(\.thought).first {
          $0.content == .text("two")
        })
      await harness.press(.up)
      await harness.press(.returnKey)
      await harness.type("x")
      harness.endEventUndoGroup()
      await harness.press(.character("l"), .command)
      #expect(harness.list.focus == .picker)
      let editor = try #require(
        PanelHarness.views(of: EditTextView.self, in: harness.hosting).first)
      try FileManager.default.removeItem(at: newest.file)
      try harness.fixture.deliver()
      #expect(await PanelHarness.waitUntil { editor.string.isEmpty })
      harness.endEventUndoGroup()
      #expect(
        !harness.panel.sharedUndoManager.canUndo, "typing from a closed edit stayed undoable")
    }
  }

  @Test func commandZOnTheListBringsBackADeletedThought() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.delete, .command)
      await harness.actions.pending?.value
      #expect(try harness.storedTexts.sorted() == ["one"])
      await harness.press(.character("z"), .command)
      await harness.actions.pending?.value
      #expect(try harness.storedTexts.sorted() == ["one", "two"])
    }
  }

  @Test(arguments: [false, true])
  func commandZAfterTypingInTheMenuAndClosingItBringsBackADeletedThought(_ eventGroups: Bool)
    async throws
  {
    try await PanelHarness.run { harness in
      try harness.seed(["one", "two", "three"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.delete, .command)
      await harness.actions.pending?.value
      #expect(try harness.storedTexts.sorted() == ["one", "two"])
      #expect(!harness.list.selection.isEmpty)
      if eventGroups { harness.endEventUndoGroup() }
      await harness.press(.character("k"), .command)
      #expect(harness.list.isMenuOpen)
      await harness.type("x")
      #expect(harness.list.menuQuery == "x")
      if eventGroups { harness.endEventUndoGroup() }
      await harness.press(.escape)
      #expect(!harness.list.isMenuOpen)
      await harness.press(.character("z"), .command)
      await harness.actions.pending?.value
      let texts = try harness.storedTexts.sorted()
      #expect(texts == ["one", "three", "two"])
    }
  }
}

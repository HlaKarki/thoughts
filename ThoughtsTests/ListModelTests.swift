import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
struct ListModelTests {
  @Test func selectionKeepsTheAnchorFirstAndClampsAtTheEnds() throws {
    let fixture = try ListFixture()
    for (offset, text) in ["a", "b", "c", "d"].enumerated() {
      try fixture.addText(text, daysAgo: Double(5 - offset))
    }
    try fixture.reload()
    let names = fixture.model.visible.map(\.fileName)
    fixture.model.moveSelection(by: 1, extend: false)
    #expect(fixture.model.selection == [names[0]])
    fixture.model.select(names[1], extend: false)
    fixture.model.moveSelection(by: 2, extend: true)
    #expect(fixture.model.selection == [names[1], names[2], names[3]])
    fixture.model.moveSelection(by: -5, extend: true)
    #expect(fixture.model.selection == [names[1], names[0]])
    fixture.model.moveSelection(by: 9, extend: false)
    #expect(fixture.model.selection == [names[3]])
  }

  @Test func commandClickAddsAndRemovesOneThoughtWithoutLosingTheOthers() throws {
    let fixture = try ListFixture()
    for (offset, text) in ["a", "b", "c", "d"].enumerated() {
      try fixture.addText(text, daysAgo: Double(5 - offset))
    }
    try fixture.reload()
    let names = fixture.model.visible.map(\.fileName)
    fixture.model.select(names[0], extend: false)
    fixture.model.select(names[2], extend: false, toggle: true)
    #expect(fixture.model.selection == [names[0], names[2]])
    #expect(!fixture.model.followsCursor)
    fixture.model.select(names[3], extend: false, toggle: true)
    fixture.model.select(names[0], extend: false, toggle: true)
    #expect(fixture.model.selection == [names[2], names[3]])
    fixture.model.select(names[3], extend: false, toggle: true)
    #expect(fixture.model.selection == [names[2]])
    #expect(!fixture.model.followsCursor)
    fixture.model.select(names[3], extend: false, toggle: true)
    fixture.model.moveSelection(by: -1, extend: true)
    #expect(fixture.model.selection == [names[2]])
    #expect(fixture.model.followsCursor)
  }

  @Test func clearedThoughtsShowOnlyWhileSearching() throws {
    let fixture = try ListFixture()
    try fixture.addText("keep this one", daysAgo: 2)
    try fixture.addText("archive this one", daysAgo: 1, done: true)
    _ = try fixture.store.clearDone()
    try fixture.reload()
    #expect(fixture.model.visible.count == 1)
    fixture.model.query = "archive"
    #expect(fixture.model.visible.count == 1)
    #expect(fixture.model.visible.first?.isCleared == true)
    fixture.model.query = ""
    #expect(fixture.model.visible.first?.isCleared == false)
  }

  @Test func updatedNamesTheModelDoesNotHoldBecomeAdds() throws {
    let fixture = try ListFixture()
    try fixture.addText("first", daysAgo: 2)
    try fixture.reload()
    #expect(fixture.model.entries.count == 1)
    let late = try fixture.addText("second", daysAgo: 1)
    _ = try fixture.sync.reconcile(nil)
    let name = late.file.lastPathComponent
    fixture.model.apply(IndexChanges(updated: [name]))
    #expect(fixture.model.entries.count == 2)
    #expect(fixture.model.addedCount == 1)
    fixture.model.apply(IndexChanges(removed: ["gone.md"]))
    #expect(fixture.model.entries.count == 2)
    #expect(fixture.model.addedCount == 1)
  }

  @Test func hintStaysWhileThePanelIsHidden() async throws {
    let fixture = try ListFixture()
    fixture.model.tell("The folder is unavailable")
    try await Task.sleep(for: .milliseconds(150))
    #expect(fixture.model.feedback?.text == "The folder is unavailable")
    fixture.model.panelDidShow()
    #expect(fixture.model.feedback?.text == "The folder is unavailable")
    fixture.model.panelDidHide()
    #expect(fixture.model.feedback?.text == "The folder is unavailable")
  }

  @Test(arguments: [true, false])
  func aHeldSearchRowThatStoppedMatchingTakesTheSelectionWhenItLeaves(_ editing: Bool) throws {
    let fixture = try ListFixture()
    let rows = try ["foo one", "foo two", "foo three"].enumerated().map { offset, text in
      try fixture.addText(text, daysAgo: Double(3 - offset))
    }
    try fixture.reload()
    let model = fixture.model
    let names = rows.map { $0.file.lastPathComponent }
    model.query = "foo"
    model.select(names[1], extend: false)
    model.perform(editing ? .edit : .openLabels)
    let saved = try fixture.store.setText("two", of: rows[1].id, expected: rows[1].version)
    try fixture.deliver()
    #expect(model.visible.map(\.fileName) == names)
    if editing {
      model.finishEdit(.saved(saved), for: names[1])
    } else {
      model.perform(.pickerClose)
    }
    #expect(model.visible.map(\.fileName) == [names[0], names[2]])
    #expect(model.selection == [names[0]])
  }

  enum FilterChange: CaseIterable {
    case nextLabel, previousLabel, click, commandClick, showLabel, clearHashInSearch
  }

  private static func twoLabels() throws -> (fixture: ListFixture, names: [String]) {
    let fixture = try ListFixture()
    let rows = try [("first", "work"), ("second", "prompt"), ("third", "work")]
      .enumerated().map { offset, row in
        try fixture.addText(row.0, daysAgo: Double(3 - offset), tags: [row.1])
      }
    try fixture.reload()
    return (fixture, rows.map { $0.file.lastPathComponent })
  }

  @Test(arguments: FilterChange.allCases)
  func aFilterChangeMovesTheSelectionOffAHiddenRow(_ change: FilterChange) throws {
    let (fixture, names) = try Self.twoLabels()
    let model = fixture.model
    var previewed: String?
    model.onPreviewChange = { previewed = $0?.file.lastPathComponent }
    switch change {
    case .nextLabel: model.strip.select("prompt")
    case .clearHashInSearch:
      model.strip.select("work")
      model.query = "#prompt"
    default:
      model.strip.select("prompt")
      model.strip.toggle("work")
    }
    model.select(names[1], extend: false)
    if change == .clearHashInSearch {
      model.focus = .search
    } else {
      model.perform(.preview)
      #expect(previewed == names[1])
    }

    switch change {
    case .nextLabel: model.perform(.stepLabel(1))
    case .previousLabel: model.perform(.stepLabel(-1))
    case .click: model.pick("work", .click)
    case .commandClick: model.pick("prompt", .command)
    case .showLabel: model.showLabel("work")
    case .clearHashInSearch: model.perform(.clearHashtag)
    }

    #expect(model.visible.map(\.fileName) == [names[0], names[2]])
    if change == .clearHashInSearch {
      #expect(model.selection.isEmpty)
      #expect(model.focus == .search)
    } else {
      #expect(model.selection == [names[0]])
      #expect(model.focus == .list)
      #expect(model.isPreviewing)
      #expect(previewed == names[0])

      model.strip.add("nothing")
      model.pick("nothing", .click)
      #expect(model.selection.isEmpty)
      #expect(model.focus == .input)
      #expect(!model.isPreviewing)
    }
  }

  enum SearchChange: CaseIterable { case chip, lateResults }

  @Test(arguments: SearchChange.allCases)
  func aSearchThatEndsUnderTheListHandsOverTheSelection(_ change: SearchChange) throws {
    let fixture = try ListFixture()
    let names = try [("first", "prompt"), ("second", "project"), ("third", "prompt")]
      .enumerated().map { offset, row in
        try fixture.addText(row.0, daysAgo: Double(3 - offset), tags: [row.1])
          .file.lastPathComponent
      }
    try fixture.reload()
    let model = fixture.model
    if change == .chip { model.query = "#pro" }
    model.select(names[1], extend: false)
    switch change {
    case .chip: model.pick("prompt", .click)
    case .lateResults: model.query = "label:prompt"
    }
    #expect(model.visible.map(\.fileName) == [names[0], names[2]])
    #expect(model.selection == [names[0]])
    #expect(model.focus == .list)
  }

  @Test func anOutsideChangeMovesTheSelectionWithoutScrolling() throws {
    let fixture = try ListFixture()
    let rows = try ["one", "two", "three"].enumerated().map { offset, text in
      try fixture.addText(text, daysAgo: Double(3 - offset), tags: ["work"])
    }
    try fixture.reload()
    let model = fixture.model
    model.strip.select("work")
    model.perform(.selectNewest)
    model.perform(.move(-1))
    #expect(model.followsCursor)
    try fixture.retag(rows[1], to: [])
    try fixture.deliver()
    #expect(model.selection == [rows[0].file.lastPathComponent])
    #expect(!model.followsCursor)
  }

  @Test(arguments: [false, true])
  func theMenuOpenedFromTheListLeavesAShownRowSelected(_ keepsOpen: Bool) throws {
    let (fixture, names) = try Self.twoLabels()
    let model = fixture.model
    model.strip.add("nothing")
    model.strip.select("prompt")
    model.strip.toggle("work")
    model.select(names[1], extend: false)
    func pick(_ label: String) {
      model.labelMenu?.query = label
      model.perform(keepsOpen ? .labelMenuToggle : .labelMenuPick)
    }

    model.openLabelMenu()
    pick(keepsOpen ? "prompt" : "work")
    try fixture.reload()
    if keepsOpen { model.perform(.labelMenuClose) }
    #expect(model.selection == [names[0]])
    #expect(model.focus == .list)

    model.openLabelMenu()
    pick("nothing")
    if keepsOpen {
      pick("work")
      #expect(model.focus == .labelMenu)
      model.perform(.labelMenuClose)
    }
    #expect(model.visible.isEmpty)
    #expect(model.selection.isEmpty)
    #expect(model.focus == .input)
  }

  @Test func actionsMenuFiltersRunsAndHandsTheCommandOn() throws {
    let fixture = try ListFixture()
    let thought = try fixture.addText("one", daysAgo: 1)
    try fixture.reload()
    var forwarded: [KeyCommand] = []
    fixture.model.onCommand = { forwarded.append($0) }
    fixture.model.perform(.actionsMenu)
    #expect(fixture.model.isMenuOpen)
    #expect(fixture.model.menuItems.map(\.id) == ["newLabel"])
    fixture.model.perform(.menuClose)
    fixture.model.select(thought.file.lastPathComponent, extend: false)
    fixture.model.perform(.actionsMenu)
    #expect(fixture.model.isMenuOpen)
    #expect(fixture.model.focus == .menu)
    fixture.model.menuQuery = "mark"
    #expect(fixture.model.menuItems.map(\.id) == ["toggleDone"])
    fixture.model.perform(.menuMove(5))
    #expect(fixture.model.menuHighlight == 0)
    fixture.model.perform(.menuRun)
    #expect(!fixture.model.isMenuOpen)
    #expect(fixture.model.focus == .list)
    #expect(fixture.model.menuQuery.isEmpty)
    #expect(forwarded == [.toggleDone])
    fixture.model.perform(.actionsMenu)
    fixture.model.perform(.menuClose)
    #expect(fixture.model.focus == .list)
    #expect(forwarded == [.toggleDone])
  }

  @Test func previewFollowsTheSelectionAndClosesOnEsc() throws {
    let fixture = try ListFixture()
    let first = try fixture.addText("one", daysAgo: 2)
    let second = try fixture.addText("two", daysAgo: 1)
    try fixture.reload()
    var shown: [String?] = []
    fixture.model.onPreviewChange = { shown.append($0.map { $0.file.lastPathComponent }) }
    fixture.model.perform(.preview)
    #expect(!fixture.model.isPreviewing)
    fixture.model.select(first.file.lastPathComponent, extend: false)
    fixture.model.perform(.preview)
    #expect(fixture.model.isPreviewing)
    fixture.model.perform(.move(1))
    #expect(fixture.model.previewThought?.id == second.id)
    fixture.model.perform(.backToInput)
    #expect(!fixture.model.isPreviewing)
    #expect(fixture.model.selection == [second.file.lastPathComponent])
    #expect(
      shown == [
        first.file.lastPathComponent, second.file.lastPathComponent, nil,
      ])
  }

  private static func seeded() throws -> (fixture: ListFixture, oldest: String, newest: String) {
    let fixture = try ListFixture()
    let first = try fixture.addText("one", daysAgo: 3)
    try fixture.addText("two", daysAgo: 2)
    let last = try fixture.addText("three", daysAgo: 1)
    try fixture.reload()
    return (fixture, first.file.lastPathComponent, last.file.lastPathComponent)
  }

  @Test func downOnTheNewestRowMovesToTheInputAndClearsTheSelection() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    model.select(seed.newest, extend: false)
    model.perform(.move(1))
    #expect(model.focus == .input)
    #expect(model.selection.isEmpty)
  }

  @Test func upOnTheOldestRowMovesToSearchAndClearsTheSelection() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    model.select(seed.oldest, extend: false)
    model.perform(.move(-1))
    #expect(model.focus == .search)
    #expect(model.selection.isEmpty)
  }

  @Test func arrowsInTheMiddleOfTheListStayInTheList() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    model.select(seed.oldest, extend: false)
    model.perform(.move(1))
    #expect(model.focus == .list)
    #expect(model.selection.count == 1)
    model.perform(.move(-1))
    #expect(model.focus == .list)
    #expect(model.selection == [seed.oldest])
  }

  @Test func leavingTheListByArrowClosesThePreview() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    model.select(seed.newest, extend: false)
    model.perform(.preview)
    #expect(model.isPreviewing)
    model.perform(.move(1))
    #expect(!model.isPreviewing)
    model.select(seed.oldest, extend: false)
    model.perform(.preview)
    model.perform(.move(-1))
    #expect(!model.isPreviewing)
  }

  @Test func shiftArrowsStayClampedAtTheEnds() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    model.select(seed.newest, extend: false)
    model.perform(.extend(1))
    #expect(model.focus == .list)
    #expect(model.selection == [seed.newest])
    model.select(seed.oldest, extend: false)
    model.perform(.extend(-1))
    #expect(model.focus == .list)
    #expect(model.selection == [seed.oldest])
  }

  @Test func downFromSearchWithTheNewestSelectedGoesToTheList() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    model.select(seed.newest, extend: false)
    model.perform(.focusSearch)
    model.perform(.move(1))
    #expect(model.focus == .list)
    #expect(model.selection == [seed.newest])
  }

  @Test func typingInTheListGoesToTheInput() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    var forwarded: [KeyCommand] = []
    model.onCommand = { forwarded.append($0) }
    model.select(seed.newest, extend: false)
    model.perform(.preview)
    model.perform(.type("x"))
    #expect(model.focus == .input)
    #expect(model.selection.isEmpty)
    #expect(!model.isPreviewing)
    #expect(forwarded == [.type("x")])
    #expect(model.query.isEmpty)
  }

  @Test func typingInTheListWithAQueryGoesToTheSearch() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    var forwarded: [KeyCommand] = []
    model.onCommand = { forwarded.append($0) }
    model.query = "t"
    model.select(model.visible.map(\.fileName)[0], extend: false)
    model.perform(.type("w"))
    #expect(model.focus == .search)
    #expect(model.selection.isEmpty)
    #expect(model.query == "tw")
    #expect(forwarded.isEmpty)
  }

  @Test func clickingOutOfTheListClosesThePreview() throws {
    let seed = try Self.seeded()
    let model = seed.fixture.model
    model.select(seed.newest, extend: false)
    model.perform(.preview)
    model.focus = .input
    #expect(!model.isPreviewing)
  }
}

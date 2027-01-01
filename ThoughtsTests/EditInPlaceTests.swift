import Foundation
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct EditInPlaceTests {
  static func begin(_ rig: ThoughtActionsTests.Rig, _ thought: Thought) {
    rig.fixture.model.select(thought.file.lastPathComponent, extend: false)
    rig.fixture.model.perform(.edit)
  }

  enum Departure: Sendable {
    case labelTakenOffInTheEdit, relabeledOutsideAndUnchanged, none
  }

  struct Click: Sendable {
    let departure: Departure
    let row: Int
    var extend = false
    var toggle = false
    let expected: [Int]
  }

  nonisolated static let clicks =
    [Departure.labelTakenOffInTheEdit, .relabeledOutsideAndUnchanged]
    .flatMap { departure in
      [
        Click(departure: departure, row: 3, extend: true, expected: [3]),
        Click(departure: departure, row: 3, toggle: true, expected: [3]),
        Click(departure: departure, row: 1, toggle: true, expected: [1]),
      ]
    } + [Click(departure: .none, row: 3, extend: true, expected: [2, 3])]

  @Test(arguments: clicks)
  func aClickThatEndsAnEditActsOnWhatThePersonHadSelected(_ click: Click) async throws {
    let rig = try ThoughtActionsTests.rig()
    let model = rig.fixture.model
    model.onCommand = { rig.actions.perform($0) }
    let rows = try ["a", "b", "c", "d"].enumerated().map { offset, text in
      try rig.fixture.addText(text, daysAgo: Double(4 - offset), tags: ["prompt"])
    }
    try rig.fixture.reload()
    model.strip.select("prompt")
    let names = rows.map { $0.file.lastPathComponent }
    Self.begin(rig, rows[2])
    switch click.departure {
    case .labelTakenOffInTheEdit:
      model.perform(.openLabels)
      model.picker?.query = "prompt"
      model.perform(.pickerPick)
    case .relabeledOutsideAndUnchanged:
      try rig.fixture.retag(rows[2], to: [])
      try rig.fixture.deliver()
    case .none:
      model.editText = "c, edited"
    }
    model.select(names[click.row], extend: click.extend, toggle: click.toggle)
    await rig.actions.pending?.value
    try rig.fixture.deliver()
    #expect(model.selection == click.expected.map { names[$0] })
  }

  @Test func aSavedSearchResultThatStopsMatchingAtTheNextReloadHandsOverTheSelection()
    async throws
  {
    let rig = try ThoughtActionsTests.rig()
    let model = rig.fixture.model
    let rows = try ["foo one", "foo two", "foo three"].enumerated().map { offset, text in
      try rig.fixture.addText(text, daysAgo: Double(3 - offset))
    }
    try rig.fixture.reload()
    let names = rows.map { $0.file.lastPathComponent }
    model.query = "foo"
    EditInPlaceTests.begin(rig, rows[1])
    model.editText = "two"
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    try rig.fixture.deliver()
    #expect(model.visible.map(\.fileName) == [names[0], names[2]])
    #expect(model.selection == [names[0]])
    #expect(model.focus == .list)
  }

  @Test func markingAnOpenSearchResultDoneHandsOverTheSelection() async throws {
    let rig = try ThoughtActionsTests.rig()
    let model = rig.fixture.model
    let names = try ["one", "two", "three"].enumerated().map { offset, text in
      try rig.fixture.addText(text, daysAgo: Double(3 - offset)).file.lastPathComponent
    }
    try rig.fixture.reload()
    model.query = "is:open"
    model.select(names[1], extend: false)
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    try rig.fixture.deliver()
    #expect(model.visible.map(\.fileName) == [names[0], names[2]])
    #expect(model.selection == [names[0]])
    #expect(model.focus == .list)
  }

  @Test func enterSavesTheEditWithTheVersionReadWhenEditingBegan() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("Ask the team for the staging API key", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, thought)
    #expect(rig.fixture.model.focus == .edit)
    #expect(rig.fixture.model.editText == "Ask the team for the staging API key")
    rig.fixture.model.editText = "Ask the team for the staging and prod keys\n"
    rig.fixture.model.perform(.saveEdit)
    await rig.actions.pending?.value
    let stored = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(stored.content == .text("Ask the team for the staging and prod keys"))
    #expect(rig.fixture.model.editing == nil)
    #expect(rig.fixture.model.focus == .list)
    #expect(rig.fixture.model.selection == [thought.file.lastPathComponent])
    #expect(rig.fixture.model.entries.first?.thought?.content == stored.content)
  }

  @Test func aScreenshotEditsItsNote() async throws {
    let rig = try ThoughtActionsTests.rig()
    let shot = try rig.fixture.addScreenshot(note: "Rename fetchUser", daysAgo: 1)
    try rig.fixture.reload()
    Self.begin(rig, shot)
    #expect(rig.fixture.model.editText == "Rename fetchUser")
    rig.fixture.model.editText = ""
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    let stored = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    guard case .image(let name, let note) = stored.content else {
      Issue.record("expected a screenshot")
      return
    }
    #expect(note.isEmpty)
    #expect(name == shot.imageFileURL?.lastPathComponent)
  }

  @Test func aChangeOnDiskKeepsTheTextAndTheNextEnterSaves() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("original", daysAgo: 1)
    try rig.fixture.reload()
    Self.begin(rig, thought)
    rig.fixture.model.editText = "my version"
    _ = try rig.fixture.store.setDone(true, for: thought.id, at: ListFixture.now)
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.editing?.text == "my version")
    #expect(rig.fixture.model.editing?.isSaving == false)
    #expect(rig.fixture.model.focus == .edit)
    #expect(
      rig.fixture.model.feedback?.text == "Changed on disk. Press Enter again to save your text.")
    #expect(
      try rig.fixture.store.entries().compactMap(\.thought).first?.content == .text("original"))
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    let stored = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(stored.content == .text("my version"))
    #expect(stored.done == ListFixture.now)
    #expect(rig.fixture.model.editing == nil)
  }

  @Test func aDeletedThoughtEndsTheEdit() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("original", daysAgo: 1)
    try rig.fixture.reload()
    Self.begin(rig, thought)
    rig.fixture.model.editText = "changed my mind"
    try FileManager.default.removeItem(at: thought.file)
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.editing == nil)
    #expect(rig.fixture.model.focus == .list)
    #expect(rig.fixture.model.feedback?.text == "This thought was deleted.")
  }

  @Test func escapeCancelsWithoutWritingAndAnUnchangedTextWritesNothing() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("original", daysAgo: 1)
    try rig.fixture.reload()
    let before = try #require(try rig.fixture.store.entries().compactMap(\.thought).first).version
    Self.begin(rig, thought)
    rig.fixture.model.editText = "typed then dropped"
    rig.fixture.model.perform(.cancelEdit)
    #expect(rig.fixture.model.editing == nil)
    #expect(rig.fixture.model.focus == .list)
    Self.begin(rig, thought)
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.editing == nil)
    let after = try #require(try rig.fixture.store.entries().compactMap(\.thought).first).version
    #expect(after == before)
  }

  @Test func aBlankTextThoughtStaysInEditing() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("original", daysAgo: 1)
    try rig.fixture.reload()
    Self.begin(rig, thought)
    rig.fixture.model.editText = " \n "
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.editing != nil)
    #expect(
      try rig.fixture.store.entries().compactMap(\.thought).first?.content == .text("original"))
  }

  @Test func clickingInsideTheEditedRowKeepsTheText() throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 2)
    try rig.fixture.reload()
    Self.begin(rig, first)
    rig.fixture.model.editText = "kept while clicking inside"
    rig.fixture.model.select(first.file.lastPathComponent, extend: false)
    #expect(rig.fixture.model.editText == "kept while clicking inside")
    #expect(rig.fixture.model.focus == .edit)
  }

  @Test func clickingAnotherRowSavesTheEditThenMovesTheSelection() async throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 2)
    let second = try rig.fixture.addText("two", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, first)
    rig.fixture.model.editText = "one, edited"
    rig.fixture.model.select(second.file.lastPathComponent, extend: false)
    #expect(rig.fixture.model.selection == [first.file.lastPathComponent])
    await rig.actions.pending?.value
    #expect(rig.fixture.model.editing == nil)
    #expect(rig.fixture.model.selection == [second.file.lastPathComponent])
    #expect(rig.fixture.model.focus == .list)
    let stored = try rig.fixture.store.entries().compactMap(\.thought)
    #expect(stored.contains { $0.content == .text("one, edited") })
  }

  @Test func clickingAnotherRowWithTheTextUnchangedMovesAtOnce() throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 2)
    let second = try rig.fixture.addText("two", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, first)
    rig.fixture.model.select(second.file.lastPathComponent, extend: false)
    #expect(rig.fixture.model.editing == nil)
    #expect(rig.fixture.model.selection == [second.file.lastPathComponent])
  }

  @Test func aConflictOnClickAwayKeepsTheEditAndTheSelection() async throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 2)
    let second = try rig.fixture.addText("two", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, first)
    rig.fixture.model.editText = "my version"
    _ = try rig.fixture.store.setDone(true, for: first.id, at: ListFixture.now)
    rig.fixture.model.select(second.file.lastPathComponent, extend: false)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.editing?.name == first.file.lastPathComponent)
    #expect(rig.fixture.model.editing?.text == "my version")
    #expect(rig.fixture.model.selection == [first.file.lastPathComponent])
    #expect(
      rig.fixture.model.feedback?.text == "Changed on disk. Press Enter again to save your text.")
  }

  @Test func hidingThePanelKeepsTheEditAndItsText() throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.panelDidShow()
    Self.begin(rig, first)
    rig.fixture.model.editText = "half typed"
    rig.fixture.model.panelDidHide()
    rig.fixture.model.panelDidShow()
    #expect(rig.fixture.model.editing?.text == "half typed")
    #expect(rig.fixture.model.editing?.name == first.file.lastPathComponent)
    rig.fixture.model.perform(.cancelEdit)
    #expect(rig.fixture.model.editing == nil)
  }

  @Test func aSaveResultForAnotherRowDoesNotEndTheCurrentEdit() throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 2)
    let second = try rig.fixture.addText("two", daysAgo: 1)
    try rig.fixture.reload()
    Self.begin(rig, first)
    rig.fixture.model.perform(.cancelEdit)
    Self.begin(rig, second)
    rig.fixture.model.editText = "second, typing"
    let saved = try rig.fixture.store.setText("one, saved", of: first.id, expected: first.version)
    rig.fixture.model.finishEdit(.saved(saved), for: first.file.lastPathComponent)
    rig.fixture.model.finishEdit(.deleted, for: first.file.lastPathComponent)
    rig.fixture.model.finishEdit(.failed("nope"), for: first.file.lastPathComponent)
    #expect(rig.fixture.model.editing?.name == second.file.lastPathComponent)
    #expect(rig.fixture.model.editing?.text == "second, typing")
    #expect(rig.fixture.model.focus == .edit)
  }

  @Test func leavingTheEditForTheInputSavesItBeforeAnotherRowCanBeEdited() async throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 2)
    let second = try rig.fixture.addText("two", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, first)
    rig.fixture.model.editText = "one, edited"
    rig.fixture.model.focus = .input
    #expect(rig.fixture.model.editing?.isSaving == true)
    rig.fixture.model.perform(.selectNewest)
    rig.fixture.model.perform(.edit)
    #expect(rig.fixture.model.editing?.name == first.file.lastPathComponent)
    await rig.actions.pending?.value
    let stored = try rig.fixture.store.entries().compactMap(\.thought)
    #expect(stored.contains { $0.content == .text("one, edited") })
    #expect(rig.fixture.model.editing == nil)
    #expect(rig.fixture.model.focus == .list)
    rig.fixture.model.perform(.edit)
    #expect(rig.fixture.model.editing?.name == second.file.lastPathComponent)
  }

  @Test func leavingTheEditForSearchOrTheMenuSavesIt() async throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, first)
    rig.fixture.model.editText = "one, edited"
    rig.fixture.model.focus = .search
    await rig.actions.pending?.value
    #expect(rig.fixture.model.editing == nil)
    #expect(rig.fixture.model.focus == .search)
    let stored = try rig.fixture.store.entries().compactMap(\.thought)
    #expect(stored.first?.content == .text("one, edited"))
  }

  @Test func aConflictOnLeavingTheEditReturnsFocusToItsField() async throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 2)
    try rig.fixture.addText("two", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, first)
    rig.fixture.model.editText = "my version"
    _ = try rig.fixture.store.setDone(true, for: first.id, at: ListFixture.now)
    rig.fixture.model.focus = .input
    await rig.actions.pending?.value
    #expect(rig.fixture.model.editing?.name == first.file.lastPathComponent)
    #expect(rig.fixture.model.editing?.text == "my version")
    #expect(rig.fixture.model.focus == .edit)
    #expect(rig.fixture.model.selection == [first.file.lastPathComponent])
    #expect(
      rig.fixture.model.feedback?.text == "Changed on disk. Press Enter again to save your text.")
  }

  @Test func aBlankTextCannotBeLeftBehind() throws {
    let rig = try ThoughtActionsTests.rig()
    let first = try rig.fixture.addText("one", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, first)
    rig.fixture.model.editText = "  "
    rig.fixture.model.focus = .input
    #expect(rig.fixture.model.focus == .edit)
    #expect(rig.fixture.model.editing?.text == "  ")
  }
}

extension EditInPlaceTests {
  static func labelling(_ rig: ThoughtActionsTests.Rig) throws -> Thought {
    let thought = try rig.fixture.addText("original", daysAgo: 1)
    try rig.fixture.reload()
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    rig.fixture.model.strip.add("work")
    begin(rig, thought)
    rig.fixture.model.perform(.openLabels)
    rig.fixture.model.picker?.query = "work"
    rig.fixture.model.perform(.pickerToggle)
    return thought
  }

  @Test func editHoldsLabelsUntilReturn() async throws {
    let rig = try ThoughtActionsTests.rig()
    _ = try Self.labelling(rig)
    let model = rig.fixture.model
    #expect(model.focus == .picker)
    #expect(model.editing?.tags == ["work"])
    #expect(try rig.fixture.store.entries().compactMap(\.thought).first?.tags == [])
    model.perform(.pickerClose)
    #expect(model.focus == .edit)
    #expect(model.editing != nil)
    model.perform(.cancelEdit)
    #expect(try rig.fixture.store.entries().compactMap(\.thought).first?.tags == [])

    try rig.fixture.reload()
    let again = try #require(model.visible.first?.thought)
    Self.begin(rig, again)
    model.perform(.openLabels)
    model.picker?.query = "work"
    model.perform(.pickerToggle)
    model.perform(.pickerClose)
    model.editText = "new text"
    model.perform(.saveEdit)
    await rig.actions.pending?.value
    let stored = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(stored.tags == ["work"])
    #expect(stored.content == .text("new text"))
    rig.actions.undoManager.undo()
    let undone = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(undone.tags.isEmpty)
    #expect(undone.content == .text("original"))
  }

  @Test func aLabelOnlyEditStillSaves() async throws {
    let rig = try ThoughtActionsTests.rig()
    _ = try Self.labelling(rig)
    rig.fixture.model.perform(.pickerClose)
    rig.fixture.model.perform(.saveEdit)
    await rig.actions.pending?.value
    let stored = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(stored.tags == ["work"])
    #expect(stored.content == .text("original"))
    #expect(rig.fixture.model.editing == nil)
  }

  @Test func openingThePickerDoesNotSaveTheEdit() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("original", daysAgo: 1)
    try rig.fixture.reload()
    Self.begin(rig, thought)
    rig.fixture.model.editText = "typed but not saved"
    rig.fixture.model.perform(.openLabels)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.focus == .picker)
    #expect(rig.fixture.model.editing?.text == "typed but not saved")
    #expect(
      try rig.fixture.store.entries().compactMap(\.thought).first?.content == .text("original"))
  }

  @Test func theTagButtonCommitsAnEditBeforeOpeningThePicker() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("original", daysAgo: 1)
    try rig.fixture.reload()
    let model = rig.fixture.model
    model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, thought)
    model.editText = "edited"
    model.openInputLabels()
    await rig.actions.pending?.value
    model.perform(.pickerClose)
    #expect(model.editing == nil)
    #expect(try rig.fixture.store.entries().compactMap(\.thought).first?.content == .text("edited"))
  }

  @Test func theTagButtonDoesNotOpenWhenTheEditCannotSave() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("original", daysAgo: 1)
    try rig.fixture.reload()
    let model = rig.fixture.model
    model.onCommand = { rig.actions.perform($0) }
    Self.begin(rig, thought)
    model.editText = ""
    model.openInputLabels()
    #expect(model.picker == nil)
    #expect(model.focus == .edit)
    #expect(model.editing != nil)
  }

  @Test func aLabelOnlyEditKeepsTheBodyWhitespace() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("body", daysAgo: 1)
    let padded = "  body  \n\n"
    _ = try rig.fixture.store.setText(padded, of: thought.id, expected: thought.version)
    try rig.fixture.reload()
    let stored = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
    rig.fixture.model.strip.add("work")
    Self.begin(rig, stored)
    rig.fixture.model.perform(.openLabels)
    rig.fixture.model.picker?.query = "work"
    rig.fixture.model.perform(.pickerToggle)
    rig.fixture.model.perform(.pickerClose)
    rig.fixture.model.perform(.saveEdit)
    await rig.actions.pending?.value
    let after = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(after.tags == ["work"])
    #expect(after.content == stored.content)
  }

  @Test func aRetryAfterAChangeOnDiskKeepsLabelsAddedOutside() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("original", daysAgo: 1, tags: ["keep", "drop"])
    try rig.fixture.reload()
    let model = rig.fixture.model
    model.onCommand = { rig.actions.perform($0) }
    model.strip.add("work")
    Self.begin(rig, thought)
    model.perform(.openLabels)
    model.picker?.query = "work"
    model.perform(.pickerToggle)
    model.picker?.query = "drop"
    model.perform(.pickerToggle)
    model.perform(.pickerClose)
    try rig.fixture.retag(thought, to: ["keep", "drop", "outside"])
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    #expect(model.editing?.tags == ["keep", "outside", "work"])
    #expect(model.editing?.originalTags == ["keep", "drop", "outside"])
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    let saved = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(saved.tags == ["keep", "outside", "work"])
    rig.actions.undoManager.undo()
    let undone = try #require(try rig.fixture.store.entries().compactMap(\.thought).first)
    #expect(undone.tags == ["keep", "drop", "outside"])
  }
}

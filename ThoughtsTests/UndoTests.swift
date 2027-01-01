import AppKit
import Foundation
import Testing
import ThoughtsCore

@testable import Thoughts

final class HoldFlag: @unchecked Sendable {
  var value = false
}

@MainActor
@Suite(.throwaway)
struct UndoTests {
  static let deleteNote = "Moved to the Trash. Press ⌘Z to put it back."
  static let clearNote = "Cleared the done thoughts. Press ⌘Z to bring them back."

  static func rig() throws -> ThoughtActionsTests.Rig {
    try ActionFeedbackTests.rig().rig
  }

  static func names(_ rig: ThoughtActionsTests.Rig) -> [String] {
    rig.fixture.model.visible.map(\.fileName)
  }

  static func stored(_ rig: ThoughtActionsTests.Rig) throws -> [Thought] {
    try rig.fixture.store.entries().compactMap(\.thought)
  }

  enum Change: CaseIterable {
    case relabel, labelDelete, done, edit, delete, clearDone
  }

  @Test(arguments: Change.allCases)
  func undoAndRedoSayWhenTheFilterHidesTheThoughtTheyChanged(_ change: Change) async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText(
      "one", daysAgo: 3, done: change == .clearDone, tags: ["prompt"])
    try rig.fixture.addText("two", daysAgo: 2, tags: ["work"])
    try rig.fixture.reload()
    model.select(thought.file.lastPathComponent, extend: false)
    switch change {
    case .relabel: rig.actions.relabel(.set(rows: [thought], add: [], remove: ["prompt"]))
    case .labelDelete: rig.actions.relabel(.delete("prompt"))
    case .done: rig.actions.perform(.toggleDone)
    case .edit:
      EditInPlaceTests.begin(rig, thought)
      model.editText = "one, edited"
      rig.actions.perform(.saveEdit)
    case .delete: rig.actions.perform(.delete)
    case .clearDone: rig.actions.perform(.clearDone)
    }
    await rig.actions.pending?.value
    try rig.fixture.deliver()
    model.pick("work", .click)

    rig.actions.undoManager.undo()
    #expect(model.feedback?.text == "Undone. The filter hides that thought.")
    try rig.fixture.deliver()
    rig.actions.undoManager.redo()
    #expect(model.feedback?.text == "Redone. The filter hides that thought.")
  }

  @Test func undoUnderTheFilterThatHidTheThoughtBringsItBackWithoutALine() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("one", daysAgo: 3, tags: ["prompt"])
    try rig.fixture.reload()
    model.strip.select("prompt")
    rig.actions.relabel(.set(rows: [thought], add: [], remove: ["prompt"]))
    await rig.actions.pending?.value
    rig.actions.undoManager.undo()
    #expect(Self.names(rig) == [thought.file.lastPathComponent])
    #expect(model.selection == [thought.file.lastPathComponent])
    #expect(model.feedback == nil)
  }

  @Test func deletingKeepsTheHighlightInTheSameSpotOfTheBottomAlignedList() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let oldest = try rig.fixture.addText("oldest", daysAgo: 4)
    let middle = try rig.fixture.addText("middle", daysAgo: 3)
    let newest = try rig.fixture.addText("newest", daysAgo: 2)
    try rig.fixture.reload()
    model.select(middle.file.lastPathComponent, extend: false)
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    #expect(model.selection == [oldest.file.lastPathComponent])

    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    #expect(model.selection == [newest.file.lastPathComponent])
  }

  @Test func deleteThenUndoThenRedoMovesBothFilesOfAScreenshotBackAndForth() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let older = try rig.fixture.addText("older", daysAgo: 4)
    let shot = try rig.fixture.addScreenshot(note: "middle", daysAgo: 3)
    let newer = try rig.fixture.addText("newer", daysAgo: 2)
    let image = try #require(rig.fixture.store.imageURL(of: shot))
    try rig.fixture.reload()
    model.select(shot.file.lastPathComponent, extend: false)
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    #expect(model.feedback?.text == Self.deleteNote)
    #expect(model.feedback?.kind == .confirmation)
    #expect(!FileManager.default.fileExists(atPath: shot.file.path))
    #expect(!FileManager.default.fileExists(atPath: image.path))

    rig.actions.undoManager.undo()
    #expect(FileManager.default.fileExists(atPath: shot.file.path))
    #expect(FileManager.default.fileExists(atPath: image.path))
    try rig.fixture.reload()
    #expect(
      Self.names(rig) == [older, shot, newer].map { $0.file.lastPathComponent })
    #expect(model.selection == [shot.file.lastPathComponent])
    #expect(model.focus == .list)

    rig.actions.undoManager.redo()
    #expect(!FileManager.default.fileExists(atPath: shot.file.path))
    #expect(!FileManager.default.fileExists(atPath: image.path))
    try rig.fixture.reload()
    #expect(Self.names(rig) == [older, newer].map { $0.file.lastPathComponent })
    #expect(model.selection == [older.file.lastPathComponent])

    rig.actions.undoManager.undo()
    try rig.fixture.reload()
    #expect(model.selection == [shot.file.lastPathComponent])
  }

  @Test func deletingSeveralThoughtsIsOneStepAndSaysSo() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    try rig.fixture.addText("a", daysAgo: 5)
    let second = try rig.fixture.addText("b", daysAgo: 4)
    let third = try rig.fixture.addText("c", daysAgo: 3)
    try rig.fixture.reload()
    model.selection = [second, third].map { $0.file.lastPathComponent }
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    #expect(model.feedback?.text == "Moved 2 thoughts to the Trash. Press ⌘Z to undo.")
    rig.actions.undoManager.undo()
    try rig.fixture.reload()
    #expect(Self.names(rig).count == 3)
    #expect(model.selection == [second, third].map { $0.file.lastPathComponent })
    #expect(!rig.actions.undoManager.canUndo)
  }

  @Test func undoRightAfterDeleteBeatsTheListRefresh() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let only = try rig.fixture.addText("only", daysAgo: 1)
    try rig.fixture.reload()
    model.select(only.file.lastPathComponent, extend: false)
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    rig.actions.undoManager.undo()
    try rig.fixture.reload()
    #expect(Self.names(rig) == [only.file.lastPathComponent])
    #expect(model.selection == [only.file.lastPathComponent])
  }

  @Test func clearDoneThenUndoBringsBackExactlyTheClearedThoughts() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let first = try rig.fixture.addText("finished one", daysAgo: 4, done: true)
    let open = try rig.fixture.addText("open", daysAgo: 3)
    let second = try rig.fixture.addText("finished two", daysAgo: 2, done: true)
    try rig.fixture.reload()
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(model.feedback?.text == Self.clearNote)
    try rig.fixture.reload()
    #expect(Self.names(rig) == [open.file.lastPathComponent])

    rig.actions.undoManager.undo()
    try rig.fixture.reload()
    let all = try Self.stored(rig)
    #expect(all.allSatisfy { !$0.cleared })
    #expect(all.first { $0.id == first.id }?.done == ListFixture.now)
    #expect(Self.names(rig).count == 3)
    #expect(
      model.selection == [first, second].map { $0.file.lastPathComponent })

    rig.actions.undoManager.redo()
    try rig.fixture.reload()
    #expect(Self.names(rig) == [open.file.lastPathComponent])
    #expect(try Self.stored(rig).filter(\.cleared).count == 2)
  }

  @Test func doneThenUndoKeepsTheOriginalDateAndNotDoneComesBackWithIt() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("one", daysAgo: 3, done: true)
    try rig.fixture.reload()
    model.select(thought.file.lastPathComponent, extend: false)
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).first?.done == nil)

    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.done == ListFixture.now)
    rig.actions.undoManager.redo()
    #expect(try Self.stored(rig).first?.done == nil)
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.done == ListFixture.now)
  }

  @Test func markingDoneThenUndoThenRedoUsesTheSameDate() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("one", daysAgo: 3)
    try rig.fixture.reload()
    model.select(thought.file.lastPathComponent, extend: false)
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    let date = ListFixture.now
    #expect(try Self.stored(rig).first?.done == date)
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.done == nil)
    rig.actions.undoManager.redo()
    #expect(try Self.stored(rig).first?.done == date)
  }

  @Test func aSavedEditThenUndoRestoresTheTextAndRedoPutsItBack() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("before", daysAgo: 1)
    try rig.fixture.reload()
    EditInPlaceTests.begin(rig, thought)
    model.editText = "after\n"
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).first?.content == .text("after"))

    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.content == .text("before"))
    rig.actions.undoManager.redo()
    #expect(try Self.stored(rig).first?.content == .text("after"))
  }

  @Test func aSavedEditOnAScreenshotUndoesItsNote() async throws {
    let rig = try Self.rig()
    let shot = try rig.fixture.addScreenshot(note: "first note", daysAgo: 1)
    try rig.fixture.reload()
    EditInPlaceTests.begin(rig, shot)
    rig.fixture.model.editText = "second note"
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    rig.actions.undoManager.undo()
    guard case .image(_, let note) = try Self.stored(rig).first?.content else {
      Issue.record("expected a screenshot")
      return
    }
    #expect(note == "first note")
  }

  @Test func undoAfterTheFileChangedOnDiskSaysSoChangesNothingAndLeavesTheStack() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("one", daysAgo: 3)
    try rig.fixture.reload()
    model.select(thought.file.lastPathComponent, extend: false)
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    let edited = try #require(try Self.stored(rig).first)
    _ = try rig.fixture.store.setText("changed elsewhere", of: edited.id, expected: edited.version)

    rig.actions.undoManager.undo()
    #expect(model.feedback?.text == "Couldn't undo. The thought changed since then.")
    #expect(model.feedback?.kind == .message)
    let after = try #require(try Self.stored(rig).first)
    #expect(after.done != nil)
    #expect(after.content == .text("changed elsewhere"))
    #expect(!rig.actions.undoManager.canUndo)
    #expect(!rig.actions.undoManager.canRedo)
  }

  @Test func undoOfAFileThatWasDeletedElsewhereSaysTheThoughtChanged() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("one", daysAgo: 3)
    try rig.fixture.reload()
    model.select(thought.file.lastPathComponent, extend: false)
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    try FileManager.default.removeItem(at: thought.file)
    rig.actions.undoManager.undo()
    #expect(model.feedback?.text == "Couldn't undo. The thought changed since then.")
  }

  @Test func undoWithTheFileGoneFromTheTrashSaysSoAndTheNextUndoGoesBack() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let first = try rig.fixture.addText("one", daysAgo: 3)
    let second = try rig.fixture.addText("two", daysAgo: 2)
    try rig.fixture.reload()
    model.select(first.file.lastPathComponent, extend: false)
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    model.select(second.file.lastPathComponent, extend: false)
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    let trashed = try FileManager.default.contentsOfDirectory(
      at: rig.trashed.folder, includingPropertiesForKeys: nil)
    for slot in trashed { try FileManager.default.removeItem(at: slot) }

    rig.actions.undoManager.undo()
    #expect(model.feedback?.text == "Couldn't put it back. It's no longer in the Trash.")
    #expect(!FileManager.default.fileExists(atPath: second.file.path))
    #expect(rig.actions.undoManager.canUndo)
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.done == nil)
  }

  @Test func undoWithTheNameTakenSaysSoAndKeepsTheFileThatIsThere() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let only = try rig.fixture.addText("only", daysAgo: 1)
    try rig.fixture.reload()
    model.select(only.file.lastPathComponent, extend: false)
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    try Data("newer".utf8).write(to: only.file)

    rig.actions.undoManager.undo()
    #expect(
      model.feedback?.text
        == "Couldn't put it back. A file with that name is already in the folder.")
    #expect(try Data(contentsOf: only.file) == Data("newer".utf8))
    #expect(!rig.actions.undoManager.canUndo)
  }

  @Test func commandZWithNothingToUndoOrRedoSaysSoInsteadOfBeeping() throws {
    let rig = try Self.rig()
    let panel = ThoughtsPanel(content: NSView())
    panel.onNothingToDo = { [actions = rig.actions] in actions.nothingToDo($0) }
    let undo = try PanelKeyEquivalentTests.event("z", .command, code: 6, window: panel.windowNumber)
    #expect(panel.performKeyEquivalent(with: undo))
    #expect(rig.fixture.model.feedback?.text == "Nothing to undo")
    #expect(rig.fixture.model.feedback?.kind == .message)
    let redo = try PanelKeyEquivalentTests.event(
      "z", [.command, .shift], code: 6, window: panel.windowNumber)
    #expect(panel.performKeyEquivalent(with: redo))
    #expect(rig.fixture.model.feedback?.text == "Nothing to redo")
  }

  @Test func commandZAndShiftCommandZReachTheSharedStackWithTheListFocused() async throws {
    let fixture = try ListFixture()
    fixture.model.panelDidShow()
    let panel = ThoughtsPanel(content: NSView())
    let trash = FakeTrash(folder: fixture.root.appendingPathComponent("Trash"))
    let actions = ThoughtActions(
      list: fixture.model, location: fixture.location,
      pasteboard: PasteboardWriter(
        pasteboard: Throwaway.pasteboard()),
      trash: { try trash.move($0) }, undoManager: panel.sharedUndoManager)
    let only = try fixture.addText("only", daysAgo: 1)
    try fixture.reload()
    fixture.model.select(only.file.lastPathComponent, extend: false)
    actions.perform(.delete)
    await actions.pending?.value
    #expect(panel.undoManager === panel.sharedUndoManager)
    let undo = try PanelKeyEquivalentTests.event("z", .command, code: 6, window: panel.windowNumber)
    #expect(panel.performKeyEquivalent(with: undo))
    #expect(FileManager.default.fileExists(atPath: only.file.path))
    let redo = try PanelKeyEquivalentTests.event(
      "z", [.command, .shift], code: 6, window: panel.windowNumber)
    #expect(panel.performKeyEquivalent(with: redo))
    #expect(!FileManager.default.fileExists(atPath: only.file.path))
  }

  @Test func commandZRightAfterADeleteWaitsForItAndUndoesIt() async throws {
    let fixture = try ListFixture()
    fixture.model.panelDidShow()
    let panel = ThoughtsPanel(content: NSView())
    let trash = FakeTrash(folder: fixture.root.appendingPathComponent("Trash"))
    let actions = ThoughtActions(
      list: fixture.model, location: fixture.location,
      pasteboard: PasteboardWriter(
        pasteboard: Throwaway.pasteboard()),
      trash: { try trash.move($0) }, undoManager: panel.sharedUndoManager)
    panel.onNothingToDo = { actions.nothingToDo($0) }
    panel.defersHistory = { actions.deferIfBusy($0) }
    let only = try fixture.addText("only", daysAgo: 1)
    try fixture.reload()
    fixture.model.select(only.file.lastPathComponent, extend: false)
    actions.perform(.delete)
    let undo = try PanelKeyEquivalentTests.event("z", .command, code: 6, window: panel.windowNumber)
    #expect(panel.performKeyEquivalent(with: undo))
    await actions.pending?.value
    #expect(FileManager.default.fileExists(atPath: only.file.path))
    #expect(fixture.model.feedback?.text != "Nothing to undo")
    #expect(actions.busy == 0)
  }

  @Test func aDeleteThatFailsOnTheSecondOfThreeUndoesExactlyTheFirst() async throws {
    let fixture = try ListFixture()
    fixture.model.panelDidShow()
    let trash = FakeTrash(folder: fixture.root.appendingPathComponent("Trash"), failingOn: 2)
    let undoManager = UndoManager()
    undoManager.groupsByEvent = false
    let actions = ThoughtActions(
      list: fixture.model, location: fixture.location,
      pasteboard: PasteboardWriter(
        pasteboard: Throwaway.pasteboard()),
      trash: { try trash.move($0) }, undoManager: undoManager)
    let first = try fixture.addText("one", daysAgo: 3)
    let second = try fixture.addText("two", daysAgo: 2)
    let third = try fixture.addText("three", daysAgo: 1)
    try fixture.addText("not selected", daysAgo: 4)
    try fixture.reload()
    fixture.model.focus = .list
    fixture.model.selection = [first, second, third].map { $0.file.lastPathComponent }
    actions.perform(.delete)
    await actions.pending?.value
    #expect(fixture.model.selection == [second, third].map { $0.file.lastPathComponent })
    #expect(fixture.model.feedback?.text == "The Trash is full")
    #expect(fixture.model.feedback?.kind == .message)
    #expect(!FileManager.default.fileExists(atPath: first.file.path))
    #expect(FileManager.default.fileExists(atPath: second.file.path))
    #expect(FileManager.default.fileExists(atPath: third.file.path))
    #expect(fixture.model.pendingRemoval == [first.file.lastPathComponent])

    undoManager.undo()
    #expect(FileManager.default.fileExists(atPath: first.file.path))
    #expect(FileManager.default.fileExists(atPath: second.file.path))
    #expect(FileManager.default.fileExists(atPath: third.file.path))
    #expect(!undoManager.canUndo)
  }

  @Test func clearDoneThatFailsOnTheSecondOfThreeUndoesExactlyTheFirst() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let first = try rig.fixture.addText("one", daysAgo: 4, done: true)
    let second = try rig.fixture.addText("two", daysAgo: 3, done: true)
    try rig.fixture.addText("three", daysAgo: 2, done: true)
    try rig.fixture.reload()
    try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: second.file.path)
    defer {
      try? FileManager.default.setAttributes(
        [.immutable: false], ofItemAtPath: second.file.path)
    }
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(model.feedback?.kind == .message)
    #expect(model.feedback?.text != Self.clearNote)
    #expect(try Self.stored(rig).filter(\.cleared).map(\.id) == [first.id])

    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).allSatisfy { !$0.cleared })
    #expect(try Self.stored(rig).first { $0.id == first.id }?.done == ListFixture.now)
    #expect(!rig.actions.undoManager.canUndo)
  }

  @Test func notesThatNameCommandZLastFourSecondsAndOtherConfirmationsKeepTheirs() async throws {
    #expect(Feedback.confirmationLifetime == .milliseconds(1500))
    #expect(Feedback.messageLifetime == .seconds(4))
    #expect(Feedback(kind: .confirmation, text: "Copied").lifetime == .milliseconds(1500))
    #expect(Feedback(kind: .confirmation, text: "x", lingers: true).lifetime == .seconds(4))
    #expect(Feedback(kind: .message, text: "x").lifetime == .seconds(4))

    let (rig, gate) = try ActionFeedbackTests.rig()
    let model = rig.fixture.model
    let finished = try rig.fixture.addText("one", daysAgo: 3, done: true)
    let open = try rig.fixture.addText("two", daysAgo: 2)
    try rig.fixture.reload()
    model.select(open.file.lastPathComponent, extend: false)
    rig.actions.perform(.copy)
    #expect(await Eventually.hold { await gate.requests().count == 1 })
    #expect(await gate.requests().last == .milliseconds(1500))
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    #expect(model.feedback?.text == Self.deleteNote)
    #expect(model.feedback?.kind == .confirmation)
    #expect(await Eventually.hold { await gate.requests().count == 2 })
    #expect(await gate.requests().last == .seconds(4))
    model.select(finished.file.lastPathComponent, extend: false)
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(model.feedback?.text == Self.clearNote)
    #expect(model.feedback?.kind == .confirmation)
    #expect(await Eventually.hold { await gate.requests().count == 3 })
    #expect(await gate.requests().last == .seconds(4))
  }

  @Test func twoSavedEditsOnOneThoughtUndoAndRedoInOrder() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("zero", daysAgo: 1)
    try rig.fixture.reload()
    EditInPlaceTests.begin(rig, thought)
    model.editText = "one"
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    model.perform(.edit)
    model.editText = "two"
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).first?.content == .text("two"))

    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.content == .text("one"))
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.content == .text("zero"))
    rig.actions.undoManager.redo()
    rig.actions.undoManager.redo()
    #expect(try Self.stored(rig).first?.content == .text("two"))
    #expect(model.feedback?.kind != .message)
  }

  @Test func markDoneThenClearDoneUndoTwiceRestoresBoth() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("one", daysAgo: 1)
    try rig.fixture.reload()
    model.select(thought.file.lastPathComponent, extend: false)
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).first?.cleared == true)

    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.cleared == false)
    #expect(try Self.stored(rig).first?.done != nil)
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).first?.done == nil)
    #expect(model.feedback?.kind != .message)
    rig.actions.undoManager.redo()
    rig.actions.undoManager.redo()
    #expect(try Self.stored(rig).first?.cleared == true)
  }

  @Test func editThenMarkDoneThenMarkNotDoneUndoThreeTimes() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("zero", daysAgo: 1)
    try rig.fixture.reload()
    EditInPlaceTests.begin(rig, thought)
    model.editText = "one"
    rig.actions.perform(.saveEdit)
    await rig.actions.pending?.value
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    for _ in 0..<3 { rig.actions.undoManager.undo() }
    let stored = try #require(try Self.stored(rig).first)
    #expect(stored.content == .text("zero") && stored.done == nil)
    #expect(model.feedback?.kind != .message)
  }

  @Test func anOutsideEditAfterTwoPanelChangesIsStillRefused() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let thought = try rig.fixture.addText("one", daysAgo: 1)
    try rig.fixture.reload()
    model.select(thought.file.lastPathComponent, extend: false)
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    rig.actions.perform(.toggleDone)
    await rig.actions.pending?.value
    let latest = try #require(try Self.stored(rig).first)
    _ = try rig.fixture.store.setText("outside", of: latest.id, expected: latest.version)
    rig.actions.undoManager.undo()
    #expect(model.feedback?.text == "Couldn't undo. The thought changed since then.")
    #expect(try Self.stored(rig).first?.content == .text("outside"))
    #expect(try Self.stored(rig).first?.done == nil)
  }

  @Test func commandZWhileANewDeleteIsRunningUndoesThatDeleteNotTheOlderStep() async throws {
    let fixture = try ListFixture()
    fixture.model.panelDidShow()
    let panel = ThoughtsPanel(content: NSView())
    panel.sharedUndoManager.groupsByEvent = false
    let release = DispatchSemaphore(value: 0)
    let hold = HoldFlag()
    let trash = FakeTrash(folder: fixture.root.appendingPathComponent("Trash"))
    let actions = ThoughtActions(
      list: fixture.model, location: fixture.location,
      pasteboard: PasteboardWriter(
        pasteboard: Throwaway.pasteboard()),
      trash: { url in
        if hold.value { release.wait() }
        return try trash.move(url)
      }, undoManager: panel.sharedUndoManager,
      now: { ListFixture.now })
    panel.onNothingToDo = { actions.nothingToDo($0) }
    panel.defersHistory = { actions.deferIfBusy($0) }
    let older = try fixture.addText("older", daysAgo: 3)
    let newer = try fixture.addText("newer", daysAgo: 1)
    try fixture.reload()
    fixture.model.select(older.file.lastPathComponent, extend: false)
    actions.perform(.toggleDone)
    await actions.pending?.value
    #expect(panel.sharedUndoManager.canUndo)

    hold.value = true
    fixture.model.select(newer.file.lastPathComponent, extend: false)
    actions.perform(.delete)
    let undo = try PanelKeyEquivalentTests.event("z", .command, code: 6, window: panel.windowNumber)
    #expect(panel.performKeyEquivalent(with: undo))
    #expect(
      try fixture.store.entries().compactMap(\.thought).first { $0.id == older.id }?.done != nil)
    release.signal()
    await actions.pending?.value
    #expect(FileManager.default.fileExists(atPath: newer.file.path))
    #expect(
      try fixture.store.entries().compactMap(\.thought).first { $0.id == older.id }?.done != nil)
  }

  @Test func restoredThoughtsAreRevealedAndNeverCountAsNewAdditions() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    let old = try rig.fixture.addText("old", daysAgo: 5)
    try rig.fixture.addText("newer", daysAgo: 1)
    try rig.fixture.reload()
    model.select(old.file.lastPathComponent, extend: false)
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    try rig.fixture.reload()
    let before = model.addedCount
    rig.actions.undoManager.undo()
    _ = try rig.fixture.sync.rebuild()
    model.apply(IndexChanges(added: [old.file.lastPathComponent]))
    #expect(model.addedCount == before)
    #expect(model.selection == [old.file.lastPathComponent])

    let fresh = try rig.fixture.addText("fresh", daysAgo: 0)
    _ = try rig.fixture.sync.rebuild()
    model.apply(IndexChanges(added: [fresh.file.lastPathComponent]))
    #expect(model.addedCount == before + 1)
  }

  @Test func typingInAFieldJoinsTheSameStackAndUndoesFirstWhenItIsOnTop() async throws {
    let fixture = try ListFixture()
    fixture.model.panelDidShow()
    let edit = EditTextView()
    edit.frame = NSRect(x: 0, y: 0, width: 300, height: 40)
    let panel = ThoughtsPanel(content: edit)
    panel.sharedUndoManager.groupsByEvent = false
    let trash = FakeTrash(folder: fixture.root.appendingPathComponent("Trash"))
    let actions = ThoughtActions(
      list: fixture.model, location: fixture.location,
      pasteboard: PasteboardWriter(
        pasteboard: Throwaway.pasteboard()),
      trash: { try trash.move($0) }, undoManager: panel.sharedUndoManager)
    let only = try fixture.addText("only", daysAgo: 1)
    try fixture.reload()
    fixture.model.select(only.file.lastPathComponent, extend: false)
    actions.perform(.delete)
    await actions.pending?.value
    edit.setText("draft")
    #expect(panel.makeFirstResponder(edit))
    edit.setSelectedRange(NSRange(location: 5, length: 0))
    panel.sharedUndoManager.beginUndoGrouping()
    edit.insertText(" more", replacementRange: edit.selectedRange())
    panel.sharedUndoManager.endUndoGrouping()
    let undo = try PanelKeyEquivalentTests.event("z", .command, code: 6, window: panel.windowNumber)
    #expect(panel.performKeyEquivalent(with: undo))
    #expect(edit.string == "draft")
    #expect(!FileManager.default.fileExists(atPath: only.file.path))
    #expect(panel.performKeyEquivalent(with: undo))
    #expect(FileManager.default.fileExists(atPath: only.file.path))
    panel.makeFirstResponder(nil)
  }
}

extension UndoTests {
  static let skipLine = "Skipped 1 thought that changed on disk"

  static func labelled(_ rig: ThoughtActionsTests.Rig, count: Int) throws -> [Thought] {
    for number in 1...count {
      try rig.fixture.addText("row \(number)", daysAgo: Double(10 - number))
    }
    try rig.fixture.reload()
    let model = rig.fixture.model
    model.onCommand = { rig.actions.perform($0) }
    model.strip.add("work")
    model.selection = model.visible.map(\.fileName)
    model.focus = .list
    model.perform(.openLabels)
    model.picker?.query = "work"
    return try stored(rig)
  }

  @Test func bulkCheckIsOneUndoStep() async throws {
    let rig = try Self.rig()
    _ = try Self.labelled(rig, count: 3)
    rig.fixture.model.perform(.pickerToggle)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).allSatisfy { $0.tags == ["work"] })
    #expect(rig.fixture.model.feedback?.text == "Labelled 3 thoughts. Press ⌘Z to undo.")
    #expect(rig.actions.undoManager.canUndo)
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).allSatisfy { $0.tags.isEmpty })
    #expect(!rig.actions.undoManager.canUndo)
    rig.actions.undoManager.redo()
    #expect(try Self.stored(rig).allSatisfy { $0.tags == ["work"] })
  }

  @Test func pickingMoreKeepsThePickerOpenAndPickingClosesIt() async throws {
    let rig = try Self.rig()
    _ = try Self.labelled(rig, count: 1)
    let model = rig.fixture.model
    model.perform(.pickerToggle)
    await rig.actions.pending?.value
    #expect(model.isPickerOpen)
    model.picker?.query = "home"
    model.perform(.pickerPick)
    #expect(!model.isPickerOpen)
    #expect(model.focus == .list)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).allSatisfy { $0.tags == ["work", "home"] })
  }

  @Test func pickingAnImpossibleNameKeepsThePickerOpen() async throws {
    let rig = try Self.rig()
    _ = try Self.labelled(rig, count: 1)
    let model = rig.fixture.model
    model.picker?.query = "a b"
    model.perform(.pickerPick)
    #expect(model.isPickerOpen)
    #expect(model.feedback?.text == "Label names can't have spaces")
    #expect(try Self.stored(rig).allSatisfy { $0.tags.isEmpty })
  }

  @Test func oneThoughtUsesTheSingularChip() async throws {
    let rig = try Self.rig()
    _ = try Self.labelled(rig, count: 1)
    rig.fixture.model.perform(.pickerToggle)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.feedback?.text == "Labelled 1 thought. Press ⌘Z to undo.")
  }

  @Test func checkingAnOnLabelRemovesItFromEveryRow() async throws {
    let rig = try Self.rig()
    _ = try Self.labelled(rig, count: 2)
    rig.fixture.model.perform(.pickerToggle)
    await rig.actions.pending?.value
    try rig.fixture.reload()
    rig.fixture.model.perform(.pickerToggle)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).allSatisfy { $0.tags.isEmpty })
    #expect(rig.fixture.model.feedback?.text == "Labelled 2 thoughts. Press ⌘Z to undo.")
  }

  @Test func checkingAMixedLabelAddsItToEveryRow() async throws {
    let rig = try Self.rig()
    let rows = try Self.labelled(rig, count: 3)
    try rig.fixture.retag(rows[0], to: ["work"])
    try rig.fixture.reload()
    let picker = try #require(rig.fixture.model.picker)
    #expect(picker.items.first?.state == .mixed)
    rig.fixture.model.perform(.pickerToggle)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).allSatisfy { $0.tags == ["work"] })
  }

  @Test func undoRelabelSkipsChangedFile() async throws {
    let rig = try Self.rig()
    _ = try Self.labelled(rig, count: 3)
    rig.fixture.model.perform(.pickerToggle)
    await rig.actions.pending?.value
    let tagged = try Self.stored(rig)
    let second = tagged[1]
    _ = try rig.fixture.store.setText("changed outside", of: second.id, expected: second.version)
    rig.actions.undoManager.undo()
    let after = try Self.stored(rig)
    #expect(after[0].tags.isEmpty)
    #expect(after[1].tags == ["work"])
    #expect(after[2].tags.isEmpty)
    #expect(rig.fixture.model.feedback?.text == Self.skipLine)
  }

  @Test func aRowChangedBeforeTheRelabelIsSkippedAndCounted() async throws {
    let rig = try Self.rig()
    let rows = try Self.labelled(rig, count: 3)
    try FileManager.default.removeItem(at: rows[1].file)
    rig.fixture.model.perform(.pickerToggle)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.feedback?.text == Self.skipLine)
    #expect(try Self.stored(rig).allSatisfy { $0.tags == ["work"] })
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).allSatisfy { $0.tags.isEmpty })
  }

  @Test func theSameRowTwiceIsLabelledOnce() async throws {
    let rig = try Self.rig()
    let rows = try Self.labelled(rig, count: 1)
    rig.actions.relabel(.set(rows: rows + rows, add: ["work"], remove: []))
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).first?.tags == ["work"])
    #expect(rig.fixture.model.feedback?.text == "Labelled 1 thought. Press ⌘Z to undo.")
  }

  @Test func closingThePickerKeepsTheUndoChip() async throws {
    let rig = try Self.rig()
    _ = try Self.labelled(rig, count: 3)
    rig.fixture.model.perform(.pickerToggle)
    await rig.actions.pending?.value
    rig.fixture.model.perform(.pickerClose)
    #expect(rig.fixture.model.feedback?.text == "Labelled 3 thoughts. Press ⌘Z to undo.")
  }

  @Test func aSecondToggleBeforeTheFirstWriteLandsUndoesIt() async throws {
    let rig = try Self.rig()
    _ = try Self.labelled(rig, count: 3)
    let picker = try #require(rig.fixture.model.picker)
    rig.fixture.model.perform(.pickerToggle)
    #expect(picker.items.first?.state == .on)
    rig.fixture.model.perform(.pickerToggle)
    #expect(picker.items.first?.state == .off)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).allSatisfy { $0.tags.isEmpty })
    #expect(picker.items.first?.state == .off)
  }
}

extension UndoTests {
  static func wired(_ rig: ThoughtActionsTests.Rig) {
    rig.fixture.model.onCommand = { rig.actions.perform($0) }
  }

  static func rename(_ rig: ThoughtActionsTests.Rig, _ from: String, to name: String) async {
    let model = rig.fixture.model
    model.perform(.renameLabel(from))
    model.nameField?.text = name
    model.perform(.nameSubmit)
    await rig.actions.pending?.value
  }

  static func order(_ rig: ThoughtActionsTests.Rig) throws -> [String] {
    try LabelCatalog(location: rig.fixture.location).order(for: rig.fixture.folder)
  }

  @Test func renameRewritesEveryCasingAndClearedThoughts() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    model.strip.add("x")
    try rig.fixture.addText("one", daysAgo: 4, tags: ["Agent"])
    try rig.fixture.addText("two", daysAgo: 3, tags: ["agent", "x"])
    try rig.fixture.addText("three", daysAgo: 2, done: true, tags: ["agent"])
    _ = try rig.fixture.store.clearDone()
    try rig.fixture.reload()
    #expect(model.strip.names == ["x", "Agent"])
    model.strip.select("Agent")
    await Self.rename(rig, "Agent", to: "bots")
    #expect(try Self.stored(rig).map(\.tags) == [["bots"], ["bots", "x"], ["bots"]])
    #expect(model.strip.names == ["x", "bots"])
    #expect(model.strip.selected == ["bots"])
    #expect(try Self.order(rig) == ["x", "bots"])
    #expect(
      model.feedback?.text
        == "Renamed \u{201C}Agent\u{201D} to \u{201C}bots\u{201D} in 3 thoughts. Press ⌘Z to undo.")
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).map(\.tags) == [["Agent"], ["agent", "x"], ["agent"]])
    #expect(model.strip.names == ["x", "Agent"])
    #expect(model.strip.selected == ["Agent"])
    #expect(try Self.order(rig) == ["x", "Agent"])
    rig.actions.undoManager.redo()
    #expect(model.strip.names == ["x", "bots"])
    #expect(model.strip.selected == ["bots"])
    #expect(try Self.order(rig) == ["x", "bots"])
  }

  @Test func renamingOnlyTheCasingRewritesWithoutAsking() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 2, tags: ["agent"])
    try rig.fixture.reload()
    model.perform(.renameLabel("agent"))
    model.nameField?.text = "Agent"
    #expect(model.nameField?.note == nil)
    model.perform(.nameSubmit)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).map(\.tags) == [["Agent"]])
    #expect(model.strip.names == ["Agent"])
  }

  @Test func renameIntoExistingAsksThenMerges() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 4, tags: ["agent", "work"])
    try rig.fixture.addText("two", daysAgo: 3, tags: ["agent"])
    try rig.fixture.addText("three", daysAgo: 2, tags: ["work"])
    try rig.fixture.reload()
    #expect(model.strip.names == ["agent", "work"])
    model.strip.select("agent")
    model.perform(.renameLabel("agent"))
    model.nameField?.text = "Work"
    #expect(model.nameField?.note == "work exists. Press ↵ to merge.")
    model.perform(.nameSubmit)
    await rig.actions.pending?.value
    #expect(model.nameField != nil)
    #expect(try Self.stored(rig).map(\.tags) == [["agent", "work"], ["agent"], ["work"]])
    model.nameField?.text = "Wor"
    model.nameField?.text = "Work"
    model.perform(.nameSubmit)
    #expect(model.nameField != nil)
    #expect(try Self.stored(rig).map(\.tags) == [["agent", "work"], ["agent"], ["work"]])
    model.perform(.nameSubmit)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).map(\.tags) == [["work"], ["work"], ["work"]])
    #expect(model.strip.names == ["work"])
    #expect(model.strip.selected == [])
    #expect(try Self.order(rig) == ["work"])
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).map(\.tags) == [["agent", "work"], ["agent"], ["work"]])
    #expect(model.strip.names == ["agent", "work"])
    #expect(model.strip.selected == ["agent"])
    #expect(try Self.order(rig) == ["agent", "work"])
    rig.actions.undoManager.redo()
    #expect(model.strip.names == ["work"])
    #expect(model.strip.selected == [])
    #expect(try Self.order(rig) == ["work"])
  }

  @Test func deleteKeepsThoughtsAndFallsBackToAll() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    model.strip.add("home")
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent", "home"])
    try rig.fixture.addText("two", daysAgo: 2, tags: ["Agent"])
    try rig.fixture.reload()
    model.strip.select("agent")
    model.perform(.deleteLabel("agent"))
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).map(\.tags) == [["home"], []])
    #expect(model.strip.selected == [])
    #expect(model.strip.names == ["home"])
    #expect(try Self.order(rig) == ["home"])
    #expect(model.visible.count == 2)
    #expect(
      model.feedback?.text
        == "Deleted \u{201C}agent\u{201D} from 2 thoughts. Press ⌘Z to undo.")
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).map(\.tags) == [["agent", "home"], ["Agent"]])
    #expect(model.strip.names == ["home", "agent"])
    #expect(model.strip.selected == ["agent"])
    #expect(try Self.order(rig) == ["home", "agent"])
    rig.actions.undoManager.redo()
    #expect(model.strip.names == ["home"])
    #expect(model.strip.selected == [])
    #expect(try Self.order(rig) == ["home"])
  }

  @Test func anExistingNameInNewLabelShowsThatLabelAndTakesTheHashOutOfSearch() throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("launch plan", daysAgo: 2, tags: ["project"])
    try rig.fixture.addText("launch party", daysAgo: 1, tags: ["personal"])
    try rig.fixture.reload()
    model.strip.select("project")
    model.query = "#p launch"
    model.perform(.newLabel)
    model.nameField?.text = "personal"
    #expect(model.nameField?.note == "personal exists. Press ↵ to show it.")
    model.perform(.nameSubmit)
    #expect(model.nameField == nil)
    #expect(model.strip.selected == ["personal"])
    #expect(model.query == "launch")
  }

  @Test func newLabelFromMenuHasNoThoughts() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    let thought = try rig.fixture.addText("one", daysAgo: 2)
    try rig.fixture.reload()
    model.perform(.newLabel)
    #expect(model.focus == .name)
    model.nameField?.text = "a b"
    #expect(model.nameField?.note == "Label names can't have spaces")
    model.perform(.nameSubmit)
    #expect(model.nameField != nil)
    model.nameField?.text = "ideas"
    model.perform(.nameSubmit)
    #expect(model.nameField == nil)
    #expect(model.focus == .input)
    #expect(model.strip.names == ["ideas"])
    #expect(try Self.order(rig) == ["ideas"])
    #expect(try rig.fixture.store.entry(at: thought.file).thought?.version == thought.version)
    model.perform(.newLabel)
    model.perform(.nameClose)
    #expect(model.nameField == nil)
  }

  @Test func clearDoneOnlyVisible() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("a1", daysAgo: 5, done: true, tags: ["agent"])
    try rig.fixture.addText("a2", daysAgo: 4, done: true, tags: ["agent"])
    try rig.fixture.addText("w1", daysAgo: 3, done: true, tags: ["work"])
    try rig.fixture.addText("p1", daysAgo: 2, done: true)
    try rig.fixture.reload()
    model.strip.select("agent")
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).map(\.cleared) == [true, true, false, false])
    #expect(model.feedback?.text == "Cleared 2 done thoughts in agent. Press ⌘Z to undo.")
    rig.actions.undoManager.undo()
    #expect(try Self.stored(rig).allSatisfy { !$0.cleared })
  }

  @Test func clearDoneWithTwoLabelsKeepsTheUsualChipButStaysScoped() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("a1", daysAgo: 5, done: true, tags: ["agent"])
    try rig.fixture.addText("w1", daysAgo: 3, done: true, tags: ["work"])
    try rig.fixture.addText("p1", daysAgo: 2, done: true, tags: ["home"])
    try rig.fixture.reload()
    model.strip.select("agent")
    model.strip.toggle("work")
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).map(\.cleared) == [true, true, false])
    #expect(model.feedback?.text == Self.clearNote)
  }

  @Test func clearDoneWithNoFilterClearsEverything() async throws {
    let rig = try Self.rig()
    Self.wired(rig)
    try rig.fixture.addText("a1", daysAgo: 5, done: true, tags: ["agent"])
    try rig.fixture.addText("p1", daysAgo: 2, done: true)
    try rig.fixture.reload()
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(try Self.stored(rig).allSatisfy(\.cleared))
    #expect(rig.fixture.model.feedback?.text == Self.clearNote)
  }

  @Test func renameSkipsChangedFiles() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 4, tags: ["agent"])
    try rig.fixture.addText("two", daysAgo: 3, tags: ["agent"])
    try rig.fixture.reload()
    try Data("---\nid: [\ntags: [agent]\n---\nbroken".utf8).write(
      to: rig.fixture.folder.appendingPathComponent("broken.md"))
    await Self.rename(rig, "agent", to: "bots")
    #expect(model.feedback?.text == "Renamed in 2 thoughts, skipped 1")
    #expect(try Self.stored(rig).map(\.tags) == [["bots"], ["bots"]])
  }

  @Test func deleteSkipsChangedFiles() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 4, tags: ["agent"])
    try rig.fixture.reload()
    try Data("---\nid: [\ntags: [Agent]\n---\nbroken".utf8).write(
      to: rig.fixture.folder.appendingPathComponent("broken.md"))
    model.perform(.deleteLabel("agent"))
    await rig.actions.pending?.value
    #expect(model.feedback?.text == "Deleted from 1 thought, skipped 1")
  }

  @Test func aLiveReloadMidRunDoesNotBringBackTheOldName() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent"])
    try rig.fixture.reload()
    model.perform(.renameLabel("agent"))
    model.nameField?.text = "bots"
    model.perform(.nameSubmit)
    model.strip.refresh(from: model.entries)
    #expect(model.strip.names == ["bots"])
    #expect(try Self.order(rig) == ["bots"])
    await rig.actions.pending?.value
    try rig.fixture.reload()
    #expect(model.strip.names == ["bots"])
    #expect(try Self.order(rig) == ["bots"])
  }

  @Test func aSkippedFileThatStillCarriesTheOldNameKeepsItInTheStrip() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent"])
    try rig.fixture.reload()
    try Data("---\nid: [\ntags: [agent]\n---\nbroken".utf8).write(
      to: rig.fixture.folder.appendingPathComponent("broken.md"))
    await Self.rename(rig, "agent", to: "bots")
    #expect(model.strip.names == ["agent", "bots"])
    #expect(try Self.order(rig) == ["agent", "bots"])
  }

  @Test func onlyFrontMatterTagsCountAsSkipped() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent"])
    try rig.fixture.reload()
    try Data("---\nid: [\ntags: [\"agents\", reagent]\n---\nthe agent body".utf8).write(
      to: rig.fixture.folder.appendingPathComponent("broken.md"))
    await Self.rename(rig, "agent", to: "bots")
    #expect(model.feedback?.text.hasPrefix("Renamed ") == true)
    #expect(model.feedback?.text.contains("skipped") == false)
  }

  @Test func aFailedRunPutsTheStripBack() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent"])
    try rig.fixture.reload()
    model.strip.select("agent")
    model.perform(.deleteLabel("agent"))
    try FileManager.default.removeItem(at: rig.fixture.folder)
    await rig.actions.pending?.value
    #expect(model.strip.names == ["agent"])
    #expect(model.strip.selected == ["agent"])
    #expect(try Self.order(rig) == ["agent"])
  }

  @Test func deletingTheOnlyLabelAHashSearchMatchesEndsTheHashSearch() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("launch plan", daysAgo: 2, tags: ["project"])
    try rig.fixture.addText("fix the sink", daysAgo: 1, tags: ["home"])
    try rig.fixture.reload()
    model.query = "#pro"
    #expect(model.strip.hashPrefix == "pro")
    model.perform(.deleteLabel("project"))
    await rig.actions.pending?.value
    #expect(model.strip.hashPrefix == nil)
    #expect(model.strip.shownNames == ["home"])
    rig.actions.undoManager.undo()
    await rig.actions.pending?.value
    #expect(model.strip.hashPrefix == "pro")
  }

  @Test func deletingALabelNoThoughtCarriesRerunsTheHashSearch() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    let match = try rig.fixture.addText("pro tips", daysAgo: 2)
    try rig.fixture.addText("fix the sink", daysAgo: 1)
    try rig.fixture.reload()
    model.strip.add("project")
    model.query = "#pro"
    #expect(model.visible.isEmpty)
    model.perform(.deleteLabel("project"))
    await rig.actions.pending?.value
    #expect(model.strip.hashPrefix == nil)
    #expect(model.visible.map(\.fileName) == [match.file.lastPathComponent])
    rig.actions.undoManager.undo()
    #expect(model.strip.hashPrefix == "pro")
    #expect(model.visible.isEmpty)
  }

  @Test func deletingAndRenamingALabelWithNoThoughtsIsStillOneUndoStep() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    model.strip.add("ideas")
    model.perform(.deleteLabel("ideas"))
    await rig.actions.pending?.value
    #expect(model.strip.names == [])
    #expect(
      model.feedback?.text == "Deleted \u{201C}ideas\u{201D} from 0 thoughts. Press ⌘Z to undo.")
    rig.actions.undoManager.undo()
    #expect(model.strip.names == ["ideas"])
    #expect(try Self.order(rig) == ["ideas"])
    await Self.rename(rig, "ideas", to: "plans")
    #expect(model.strip.names == ["plans"])
    #expect(
      model.feedback?.text
        == "Renamed \u{201C}ideas\u{201D} to \u{201C}plans\u{201D} in 0 thoughts. Press ⌘Z to undo."
    )
    rig.actions.undoManager.undo()
    #expect(model.strip.names == ["ideas"])
  }

  @Test func undoKeepsLabelsMadeAfterTheRename() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    model.strip.add("x")
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent"])
    try rig.fixture.reload()
    await Self.rename(rig, "agent", to: "bots")
    model.strip.add("ideas")
    model.strip.move("ideas", to: 0)
    rig.actions.undoManager.undo()
    #expect(model.strip.names == ["ideas", "x", "agent"])
    #expect(try Self.order(rig) == ["ideas", "x", "agent"])
    rig.actions.undoManager.redo()
    #expect(model.strip.names == ["ideas", "x", "bots"])
  }

  @Test func twoRelabelsInFlightKeepTheirOwnSuppression() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent", "work"])
    try rig.fixture.reload()
    model.perform(.renameLabel("agent"))
    model.nameField?.text = "bots"
    model.perform(.nameSubmit)
    model.perform(.deleteLabel("work"))
    model.strip.refresh(from: model.entries)
    #expect(model.strip.names == ["bots"])
    await rig.actions.pending?.value
    try rig.fixture.reload()
    #expect(model.strip.names == ["bots"])
    #expect(try Self.order(rig) == ["bots"])
  }

  @Test func aMalformedFileWithWindowsLineEndingsStillCountsAsSkipped() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent"])
    try rig.fixture.reload()
    try Data("--- \r\nid: [\r\ntags: [agent]\r\n---\r\nbroken".utf8).write(
      to: rig.fixture.folder.appendingPathComponent("broken.md"))
    await Self.rename(rig, "agent", to: "bots")
    #expect(model.feedback?.text == "Renamed in 1 thought, skipped 1")
  }

  static func shape(_ rig: ThoughtActionsTests.Rig) throws -> (
    names: [String], order: [String], selected: [String]
  ) {
    (rig.fixture.model.strip.names, try order(rig), rig.fixture.model.strip.selected)
  }

  @Test func undoRedoUndoRedoKeepsTheStripRightForRenameDeleteAndMerge() async throws {
    for kind in ["rename", "delete", "merge"] {
      let rig = try Self.rig()
      let model = rig.fixture.model
      Self.wired(rig)
      try rig.fixture.addText("one", daysAgo: 3, tags: ["agent", "work"])
      try rig.fixture.reload()
      model.strip.select("agent")
      let before = try Self.shape(rig)
      #expect(before.names == ["agent", "work"])
      switch kind {
      case "rename": await Self.rename(rig, "agent", to: "bots")
      case "merge":
        model.perform(.renameLabel("agent"))
        model.nameField?.text = "work"
        model.perform(.nameSubmit)
        model.perform(.nameSubmit)
        await rig.actions.pending?.value
      default:
        model.perform(.deleteLabel("agent"))
        await rig.actions.pending?.value
      }
      let after = try Self.shape(rig)
      #expect(after.names != before.names, "\(kind)")
      for step in 1...2 {
        rig.actions.undoManager.undo()
        let undone = try Self.shape(rig)
        #expect(undone.names == before.names, "\(kind) undo \(step)")
        #expect(undone.order == before.order, "\(kind) undo \(step)")
        #expect(undone.selected == before.selected, "\(kind) undo \(step)")
        rig.actions.undoManager.redo()
        let redone = try Self.shape(rig)
        #expect(redone.names == after.names, "\(kind) redo \(step)")
        #expect(redone.order == after.order, "\(kind) redo \(step)")
        #expect(redone.selected == after.selected, "\(kind) redo \(step)")
      }
    }
  }

  @Test func aSkippedFileKeepsTheOldLabelAtItsOldIndex() async throws {
    let rig = try Self.rig()
    let model = rig.fixture.model
    Self.wired(rig)
    model.strip.add("x")
    try rig.fixture.addText("one", daysAgo: 3, tags: ["agent"])
    model.strip.add("agent")
    model.strip.add("z")
    try rig.fixture.reload()
    #expect(model.strip.names == ["x", "agent", "z"])
    try Data("---\nid: [\ntags: [agent]\n---\nbroken".utf8).write(
      to: rig.fixture.folder.appendingPathComponent("broken.md"))
    model.perform(.deleteLabel("agent"))
    await rig.actions.pending?.value
    #expect(model.strip.names == ["x", "agent", "z"])
    rig.actions.undoManager.undo()
    #expect(model.strip.names == ["x", "agent", "z"])
    await Self.rename(rig, "agent", to: "bots")
    rig.actions.undoManager.undo()
    #expect(model.strip.names == ["x", "agent", "z"])
  }

  @Test func redoingADeleteThatTheFilterHidesKeepsTheSelection() async throws {
    let rig = try UndoTests.rig()
    UndoTests.wired(rig)
    let model = rig.fixture.model
    let gone = try rig.fixture.addText("one", daysAgo: 2, tags: ["prompt"])
    let kept = try rig.fixture.addText("two", daysAgo: 1, tags: ["work"])
    try rig.fixture.reload()
    model.select(gone.file.lastPathComponent, extend: false)
    rig.actions.perform(.delete)
    await rig.actions.pending?.value
    rig.actions.undoManager.undo()
    try rig.fixture.deliver()
    model.pick("work", .click)
    model.select(kept.file.lastPathComponent, extend: false)
    rig.actions.undoManager.redo()
    #expect(model.selection == [kept.file.lastPathComponent])
    #expect(model.focus == .list)
  }
}

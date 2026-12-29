import Foundation
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct LabelPickerTests {
  static func states(_ picker: LabelPickerModel) -> [String: CheckState] {
    Dictionary(uniqueKeysWithValues: picker.items.map { ($0.name, $0.state) })
  }

  @Test func pickerStatesForRows() throws {
    let fixture = try ListFixture()
    try fixture.addText("one", daysAgo: 2, tags: ["agent"])
    try fixture.addText("two", daysAgo: 1, tags: ["agent", "work"])
    try fixture.reload()
    fixture.model.strip.add("home")
    fixture.model.selection = fixture.model.visible.map(\.fileName)
    fixture.model.focus = .list
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    #expect(fixture.model.focus == .picker)
    #expect(Self.states(picker) == ["agent": .on, "work": .mixed, "home": .off])
  }

  @Test func pickerMakesWhenNoExactMatch() throws {
    let fixture = try ListFixture()
    try fixture.addText("one", daysAgo: 1, tags: ["agent"])
    try fixture.reload()
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    picker.query = "Agen"
    #expect(
      picker.items == [
        PickerItem(name: "agent", state: .off, isMake: false),
        PickerItem(name: "Agen", state: .off, isMake: true),
      ])
    picker.query = "AGENT"
    #expect(picker.items == [PickerItem(name: "agent", state: .off, isMake: false)])
    picker.query = "a b"
    #expect(picker.items.isEmpty)
    #expect(picker.problem == .whitespace)
    #expect(picker.problem?.message == "Label names can't have spaces")
  }

  @Test func inputTargetTogglesPickedOnly() throws {
    let fixture = try ListFixture()
    let thought = try fixture.addText("one", daysAgo: 1, tags: ["agent"])
    try fixture.reload()
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    picker.query = "agent"
    _ = picker.toggle()
    #expect(fixture.input.picked == ["agent"])
    #expect(Self.states(picker) == ["agent": .on])
    _ = picker.toggle()
    #expect(fixture.input.picked.isEmpty)
    #expect(try fixture.store.entry(at: thought.file).thought?.tags == ["agent"])
    #expect(fixture.model.picker != nil)
  }

  @Test func makingALabelAddsItToTheStripAndChecksIt() throws {
    let fixture = try ListFixture()
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    picker.query = "Fresh"
    _ = picker.toggle()
    #expect(fixture.model.strip.names == ["Fresh"])
    #expect(fixture.input.picked == ["Fresh"])
    #expect(picker.query.isEmpty)
    #expect(Self.states(picker) == ["Fresh": .on])
  }

  @Test func closingReturnsFocusToWhereItCameFrom() throws {
    let fixture = try ListFixture()
    try fixture.addText("one", daysAgo: 1)
    try fixture.reload()
    fixture.model.perform(.openLabels)
    #expect(fixture.model.focus == .picker)
    fixture.model.perform(.pickerClose)
    #expect(fixture.model.picker == nil)
    #expect(fixture.model.focus == .input)
    fixture.model.selection = fixture.model.visible.map(\.fileName)
    fixture.model.focus = .list
    fixture.model.perform(.openLabels)
    fixture.model.perform(.pickerClose)
    #expect(fixture.model.focus == .list)
  }

  @Test func highlightMovesWithinTheItems() throws {
    let fixture = try ListFixture()
    for name in ["a1", "a2", "a3"] { fixture.model.strip.add(name) }
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    fixture.model.perform(.pickerMove(1))
    #expect(picker.highlight == 1)
    fixture.model.perform(.pickerMove(9))
    #expect(picker.highlight == 2)
    fixture.model.perform(.pickerMove(-9))
    #expect(picker.highlight == 0)
    fixture.model.perform(.pickerMove(2))
    picker.query = "a"
    #expect(picker.highlight == 0)
  }

  @Test func openingWithNothingSelectedInTheListSaysSo() throws {
    let fixture = try ListFixture()
    fixture.model.panelDidShow()
    fixture.model.focus = .list
    fixture.model.perform(.openLabels)
    #expect(fixture.model.picker == nil)
    #expect(fixture.model.feedback?.text == "Select a thought first")
  }

  @Test func theActionsMenuOffersLabelsForReadableSelections() {
    let items = ActionCatalog.items(for: [ActionCatalogTests.thought()])
    let labels = items.first { $0.id == "labels" }
    #expect(labels?.title == "Labels…")
    #expect(labels?.command == .openLabels)
    let broken = ThoughtEntry.malformed(
      file: URL(fileURLWithPath: "/tmp/thoughts-catalog/broken.md"), reason: "bad")
    #expect(!ActionCatalog.items(for: [broken]).contains { $0.id == "labels" })
  }
}

extension LabelPickerTests {
  enum FilterForm: CaseIterable {
    case oneLabel, twoLabels, hashSearch
  }

  static func shown(_ rig: ThoughtActionsTests.Rig) -> [String] {
    rig.fixture.model.visible.map(\.fileName)
  }

  static func pickingOffTheFilter(
    _ form: FilterForm, texts: [String]
  ) throws -> (rig: ThoughtActionsTests.Rig, names: [String]) {
    let rig = try UndoTests.rig()
    UndoTests.wired(rig)
    let model = rig.fixture.model
    let rows = try texts.enumerated().map { offset, text in
      try rig.fixture.addText(text, daysAgo: Double(texts.count - offset), tags: ["prompt"])
    }
    try rig.fixture.reload()
    switch form {
    case .oneLabel: model.strip.select("prompt")
    case .twoLabels:
      model.strip.add("agent")
      model.strip.select("prompt")
      model.strip.toggle("agent")
    case .hashSearch: model.query = "#prompt"
    }
    let names = rows.map { $0.file.lastPathComponent }
    model.select(names[names.count / 2], extend: false)
    model.perform(.openLabels)
    model.picker?.query = "prompt"
    return (rig, names)
  }

  @Test(arguments: FilterForm.allCases)
  func returnTakesARelabeledThoughtOutAndUndoBringsItBack(_ form: FilterForm) async throws {
    let (rig, names) = try Self.pickingOffTheFilter(form, texts: ["a", "b", "c"])
    let model = rig.fixture.model
    model.perform(.pickerPick)
    await rig.actions.pending?.value
    #expect(Self.shown(rig) == [names[0], names[2]])
    #expect(model.selection == [names[0]])
    #expect(model.focus == .list)

    rig.actions.undoManager.undo()
    #expect(Self.shown(rig) == names)
    #expect(model.selection == [names[1]])

    rig.actions.undoManager.redo()
    #expect(Self.shown(rig) == [names[0], names[2]])
    #expect(model.selection == [names[0]])
  }

  @Test(arguments: [true, false])
  func aLabelSearchFollowsThePickerLikeTheStrip(_ staysOpen: Bool) async throws {
    let rig = try UndoTests.rig()
    UndoTests.wired(rig)
    let model = rig.fixture.model
    let rows = try ["a", "b", "c"].enumerated().map { offset, text in
      try rig.fixture.addText(text, daysAgo: Double(4 - offset), tags: ["prompt"])
    }
    try rig.fixture.addText("never matched", daysAgo: 0.5, tags: ["work"])
    try rig.fixture.reload()
    let names = rows.map { $0.file.lastPathComponent }
    model.query = "label:prompt"
    model.select(names[1], extend: false)
    model.perform(.openLabels)
    model.picker?.query = "prompt"
    model.perform(staysOpen ? .pickerToggle : .pickerPick)
    await rig.actions.pending?.value
    try rig.fixture.deliver()
    if staysOpen {
      #expect(Self.shown(rig) == names)
      #expect(model.selection == [names[1]])
      #expect(model.isPickerOpen)
      model.perform(.pickerClose)
    }
    #expect(Self.shown(rig) == [names[0], names[2]])
    #expect(model.selection == [names[0]])
    #expect(model.focus == .list)

    rig.actions.undoManager.undo()
    try rig.fixture.deliver()
    #expect(Self.shown(rig) == names)
    #expect(model.selection == [names[1]])
  }

  @Test func pickingMoreKeepsTheThoughtUntilThePickerCloses() async throws {
    let (rig, names) = try Self.pickingOffTheFilter(.oneLabel, texts: ["only"])
    let model = rig.fixture.model
    model.perform(.pickerToggle)
    await rig.actions.pending?.value
    try rig.fixture.reload()
    #expect(Self.shown(rig) == names)
    #expect(model.selection == names)

    model.perform(.pickerClose)
    #expect(Self.shown(rig).isEmpty)
    #expect(model.selection.isEmpty)
    #expect(model.focus == .input)
    #expect(model.emptyFilterMessage == "No thoughts in prompt")
    #expect(model.feedback?.text == "Labelled 1 thought. Press ⌘Z to undo.")

    rig.actions.undoManager.undo()
    #expect(Self.shown(rig) == names)
    #expect(model.selection == names)
    #expect(model.focus == .list)
  }

  @Test func aJustSavedThoughtStaysUntilItsLabelsChange() async throws {
    let rig = try UndoTests.rig()
    UndoTests.wired(rig)
    let model = rig.fixture.model
    let old = try rig.fixture.addText("old", daysAgo: 1, tags: ["prompt"])
    try rig.fixture.reload()
    model.strip.select("prompt")
    rig.fixture.input.unpick("prompt")
    rig.fixture.input.text = "plain thought"
    await rig.fixture.input.submit()
    try rig.fixture.reload()
    #expect(Self.shown(rig).count == 2)

    model.select(Self.shown(rig)[1], extend: false)
    model.perform(.openLabels)
    model.picker?.query = "other"
    model.perform(.pickerPick)
    await rig.actions.pending?.value
    #expect(Self.shown(rig) == [old.file.lastPathComponent])
    #expect(model.selection == [old.file.lastPathComponent])
  }

  @Test func savingAnEditThatDropsTheLabelTakesTheThoughtOut() async throws {
    let (rig, names) = try Self.pickingOffTheFilter(.oneLabel, texts: ["a", "b", "c"])
    let model = rig.fixture.model
    model.perform(.pickerClose)
    model.perform(.edit)
    model.perform(.openLabels)
    model.picker?.query = "prompt"
    model.perform(.pickerPick)
    #expect(Self.shown(rig) == names)

    model.perform(.saveEdit)
    await rig.actions.pending?.value
    #expect(Self.shown(rig) == [names[0], names[2]])
    #expect(model.selection == [names[0]])
    #expect(model.focus == .list)

    rig.actions.undoManager.undo()
    #expect(Self.shown(rig) == names)
    #expect(model.selection == [names[1]])
  }

  @Test func deletingASelectedLabelTakesItsThoughtsOutOnceTheFilesAreRewritten() async throws {
    let rig = try UndoTests.rig()
    UndoTests.wired(rig)
    let model = rig.fixture.model
    let kept = try rig.fixture.addText("kept", daysAgo: 2, tags: ["prompt"])
    let leaving = try rig.fixture.addText("leaving", daysAgo: 1, tags: ["agent"])
    try rig.fixture.reload()
    model.strip.select("prompt")
    model.strip.toggle("agent")
    model.select(leaving.file.lastPathComponent, extend: false)

    rig.actions.relabel(.delete("agent"))
    #expect(Self.shown(rig).count == 2)
    await rig.actions.pending?.value
    #expect(Self.shown(rig) == [kept.file.lastPathComponent])
    #expect(model.selection == [kept.file.lastPathComponent])

    rig.actions.undoManager.undo()
    #expect(model.selection == [leaving.file.lastPathComponent])

    rig.actions.undoManager.redo()
    #expect(Self.shown(rig) == [kept.file.lastPathComponent])
    #expect(model.selection == [kept.file.lastPathComponent])
  }
}

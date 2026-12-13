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

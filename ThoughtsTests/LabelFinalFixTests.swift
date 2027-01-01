import AppKit
import Foundation
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct LabelFinalFixTests {
  @Test func theExactNameIsFirstInThePicker() throws {
    let fixture = try ListFixture()
    fixture.model.strip.add("homework")
    fixture.model.strip.add("work")
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    picker.query = "work"
    #expect(picker.items.map(\.name) == ["work", "homework"])
    _ = picker.toggle()
    #expect(fixture.input.picked == ["work"])
  }

  @Test func theExactNameIsFirstInTheHashPopup() {
    let match = HashtagToken.at(text: "#work", caret: 5, names: ["workshop", "work", "Worker"])
    #expect(match?.names == ["work", "workshop", "Worker"])
  }

  @Test func theExactNameIsPickedFirstInSearchButTheStripShowsEveryPrefixMatch() throws {
    let fixture = try ListFixture()
    fixture.model.strip.add("workshop")
    fixture.model.strip.add("work")
    fixture.model.focus = .search
    fixture.model.query = "#work"
    #expect(fixture.model.strip.shownNames == ["workshop", "work"])
    fixture.model.perform(.pickHashtag)
    #expect(fixture.model.strip.selected == ["work"])
  }

  @Test func renamingALabelRenamesItInThePickedAndTheEditSession() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("one", daysAgo: 2, tags: ["agent"])
    try rig.fixture.reload()
    rig.fixture.input.pick("agent")
    EditInPlaceTests.begin(rig, thought)
    #expect(rig.fixture.model.editing?.tags == ["agent"])
    rig.actions.relabel(.rename(from: "agent", to: "bots"))
    await rig.actions.pending?.value
    #expect(rig.fixture.input.picked == ["bots"])
    #expect(rig.fixture.model.editing?.tags == ["bots"])
    rig.actions.undoManager.undo()
    #expect(rig.fixture.input.picked == ["agent"])
    #expect(rig.fixture.model.editing?.tags == ["agent"])
    rig.actions.undoManager.redo()
    #expect(rig.fixture.input.picked == ["bots"])
    #expect(rig.fixture.model.editing?.tags == ["bots"])
  }

  @Test func deletingALabelDropsItFromThePickedAndTheEditSession() async throws {
    let rig = try ThoughtActionsTests.rig()
    let thought = try rig.fixture.addText("one", daysAgo: 2, tags: ["agent", "work"])
    try rig.fixture.reload()
    rig.fixture.input.pick("agent")
    rig.fixture.input.pick("work")
    EditInPlaceTests.begin(rig, thought)
    rig.actions.relabel(.delete("agent"))
    await rig.actions.pending?.value
    #expect(rig.fixture.input.picked == ["work"])
    #expect(rig.fixture.model.editing?.tags == ["work"])
  }

  @Test func labelCountsFollowTheEntries() throws {
    let fixture = try ListFixture()
    let first = try fixture.addText("one", daysAgo: 3, tags: ["Agent"])
    try fixture.addText("two", daysAgo: 2, tags: ["agent", "work"])
    try fixture.reload()
    #expect(fixture.model.labelCounts == ["agent": 2, "work": 1])
    #expect(fixture.model.thoughtCount(carrying: "AGENT") == 2)
    try fixture.retag(first, to: [])
    try fixture.reload()
    #expect(fixture.model.labelCounts == ["agent": 1, "work": 1])
  }

  @Test func aBatchReplaceUpdatesKnownThoughtsAndSkipsUnknownOnes() throws {
    let fixture = try ListFixture()
    var first = try fixture.addText("one", daysAgo: 3, tags: ["agent"])
    var second = try fixture.addText("two", daysAgo: 2, tags: ["agent", "work"])
    try fixture.reload()
    let stranger = Thought(
      id: try #require(ThoughtID(rawValue: "stranger")), created: first.created,
      content: first.content, tags: ["ghost"],
      file: first.file.deletingLastPathComponent().appendingPathComponent("stranger.md"),
      version: first.version)
    first.tags = ["work"]
    second.tags = []
    fixture.model.replace([first, stranger, second])
    #expect(
      fixture.model.entries.compactMap { $0.thought?.tags }.sorted { $0.count < $1.count } == [
        [], ["work"],
      ])
    #expect(fixture.model.labelCounts == ["work": 1])
    #expect(fixture.model.thoughtCount(carrying: "agent") == 0)
    #expect(fixture.model.thoughtCount(carrying: "ghost") == 0)
  }

  @Test func clearDoneUnderAFilterSaysNothingHere() async throws {
    let rig = try ThoughtActionsTests.rig()
    try rig.fixture.addText("finished", daysAgo: 3, done: true, tags: ["agent"])
    try rig.fixture.addText("open", daysAgo: 2, tags: ["work"])
    try rig.fixture.reload()
    rig.fixture.model.strip.select("work")
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(rig.fixture.model.feedback?.text == "Nothing here is marked done")
  }

  enum Hold: CaseIterable {
    case labelRename, relabel, edit
  }

  @Test(arguments: Hold.allCases)
  func clearDoneLeavesARowThatOnlyAHoldKeptOutsideTheFilterJustPicked(_ hold: Hold) async throws {
    let rig = try ThoughtActionsTests.rig()
    let model = rig.fixture.model
    let outside = try rig.fixture.addText("outside", daysAgo: 3, done: true, tags: ["agent"])
    let inside = try rig.fixture.addText("inside", daysAgo: 2, done: true, tags: ["work"])
    try rig.fixture.reload()
    switch hold {
    case .labelRename:
      rig.actions.relabel(.rename(from: "agent", to: "bots"))
    case .relabel:
      rig.actions.relabel(.set(rows: [outside], add: ["urgent"], remove: []))
    case .edit:
      EditInPlaceTests.begin(rig, outside)
    }
    model.pick("work", .click)
    rig.actions.perform(.clearDone)
    await rig.actions.pending?.value
    #expect(try rig.fixture.store.entry(at: inside.file).isCleared)
    #expect(try !rig.fixture.store.entry(at: outside.file).isCleared)
  }

  @Test func theMenuOpensWithOnlyLabelItemsWhenNothingIsSelected() throws {
    let fixture = try ListFixture()
    fixture.model.strip.add("agent")
    fixture.model.focus = .list
    fixture.model.perform(.actionsMenu)
    #expect(fixture.model.isMenuOpen)
    #expect(fixture.model.menuItems.map(\.title) == ["Filter by label…", "New label…"])
    fixture.model.perform(.menuClose)
    fixture.model.strip.select("agent")
    fixture.model.perform(.actionsMenu)
    #expect(
      fixture.model.menuItems.map(\.title) == [
        "Filter by label…", "New label…", "Rename \u{201C}agent\u{201D}…",
        "Delete \u{201C}agent\u{201D}",
      ])
  }

  @Test func announcementsNameTheMatchesAndTheHighlightedRow() {
    #expect(LabelAnnouncement.opened(count: 3) == "3 labels match")
    #expect(LabelAnnouncement.opened(count: 1) == "1 label matches")
    #expect(LabelAnnouncement.highlighted(name: "agent", count: 2) == "agent, 2 thoughts")
    #expect(LabelAnnouncement.highlighted(name: "agent", count: 1) == "agent, 1 thought")
    #expect(
      LabelAnnouncement.highlighted(name: "agent", count: 2, isChecked: true)
        == "agent, Checked, 2 thoughts")
    #expect(
      LabelAnnouncement.highlighted(name: "agent", count: 1, isChecked: false)
        == "agent, 1 thought")
    #expect(LabelAnnouncement.makeRow(name: "ideas") == "Make label \u{201C}ideas\u{201D}")
  }

  @Test func theStripTabActionsCallTheModel() {
    let strip = LabelStripModel(names: ["a", "b", "c"])
    strip.addToFilter("b")
    strip.addToFilter("c")
    #expect(strip.selected == ["b", "c"])
    strip.nudge("b", by: 1)
    #expect(strip.names == ["a", "c", "b"])
    strip.nudge("a", by: -1)
    #expect(strip.names == ["a", "c", "b"])
    strip.nudge("b", by: -1)
    #expect(strip.names == ["a", "b", "c"])
  }

  @Test func theBoldMatchFollowsTheLabelKey() {
    #expect(StripTab.matchedLength(of: "Straße", matched: "STRASSE") == 6)
    #expect(StripTab.matchedLength(of: "Agent", matched: "ag") == 2)
    #expect(StripTab.matchedLength(of: "Agent", matched: "x") == nil)
  }
}

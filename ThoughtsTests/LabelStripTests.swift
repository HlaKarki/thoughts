import AppKit
import SwiftUI
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct LabelStripTests {
  private func thought(_ name: String, tags: [String]) -> Thought {
    Thought(
      id: ThoughtID(rawValue: name)!, created: ListFixture.now, content: .text(name), tags: tags,
      file: URL(fileURLWithPath: "/tmp/\(name).md"),
      version: FileVersion(modified: ListFixture.now, size: 1))
  }

  @Test func selectToggleStep() {
    let strip = LabelStripModel(names: ["agent", "work", "home"])
    strip.select("work")
    #expect(strip.selected == ["work"])
    strip.select("work")
    #expect(strip.selected == [])
    strip.select("agent")
    strip.toggle("home")
    #expect(strip.selected == ["agent", "home"])
    strip.select(nil)
    strip.step(-1)
    #expect(strip.selected == ["home"])
    strip.step(1)
    #expect(strip.selected == [])
  }

  @Test func admitsEitherLabelAndStickyRows() {
    let strip = LabelStripModel(names: ["agent", "work", "home"])
    strip.select("agent")
    strip.toggle("home")
    #expect(strip.admits(thought("h.md", tags: ["Home"]), name: "h.md"))
    #expect(!strip.admits(thought("w.md", tags: ["work"]), name: "w.md"))
    strip.keepSaved("w.md", tags: ["work"])
    #expect(strip.admits(thought("w.md", tags: ["work"]), name: "w.md"))
    strip.select("work")
    #expect(!strip.admits(thought("a.md", tags: ["agent"]), name: "a.md"))
    strip.select(nil)
    strip.select("agent")
    #expect(!strip.admits(thought("w.md", tags: ["work"]), name: "w.md"))
  }

  @Test func defaultPickedOnlyForOneLabel() {
    let strip = LabelStripModel(names: ["agent", "work", "home"])
    #expect(strip.defaultPicked == [])
    strip.select("agent")
    #expect(strip.defaultPicked == ["agent"])
    strip.toggle("home")
    #expect(strip.defaultPicked == [])
  }

  @Test func addAppendsOnceAndSavesTheOrder() throws {
    var saved: [[String]] = []
    let strip = LabelStripModel(
      names: ["agent"], store: LabelStripStore(load: { ["agent"] }, save: { saved.append($0) }))
    strip.add("work")
    strip.add("WORK")
    #expect(strip.names == ["agent", "work"])
    #expect(saved == [["agent", "work"]])
  }

  @Test func hashPrefixInSearch() {
    #expect(HashtagToken.searchPrefix(in: "#ag fix", names: ["agent"])! == ("ag", "fix"))
    #expect(HashtagToken.searchPrefix(in: "fix #AG", names: ["agent"])! == ("AG", "fix"))
    #expect(HashtagToken.searchPrefix(in: "#zz fix", names: ["agent"]) == nil)
    #expect(HashtagToken.searchPrefix(in: "# fix", names: ["agent"]) == nil)
  }

  @Test func hashPrefixNarrowsTheStrip() {
    let strip = LabelStripModel(names: ["agent", "work", "area"])
    strip.hashPrefix = "a"
    #expect(strip.shownNames == ["agent", "area"])
    #expect(strip.activeNames == ["agent", "area"])
  }

  @Test func refreshKeepsSavedOrderAndWritesOnlyChanges() throws {
    let fixture = try ListFixture()
    let catalog = LabelCatalog(location: fixture.location)
    try catalog.setOrder(["work", "agent"], for: fixture.folder)
    try fixture.addText("a", daysAgo: 1, tags: ["zeta", "agent"])
    try fixture.addText("b", daysAgo: 2, tags: ["Beta"])
    try fixture.reload()
    #expect(fixture.model.strip.names == ["work", "agent", "Beta", "zeta"])
    #expect(try catalog.order(for: fixture.folder) == ["work", "agent", "Beta", "zeta"])
  }

  @Test func filterAndSearchIntersect() async throws {
    let fixture = try ListFixture()
    try fixture.addText("buy milk", daysAgo: 4, tags: ["work"])
    try fixture.addText("buy milk too", daysAgo: 3, tags: ["home"])
    try fixture.addText("call mom", daysAgo: 2, tags: ["work"])
    try fixture.reload()
    fixture.model.strip.select("work")
    #expect(fixture.model.visible.count == 2)
    fixture.model.query = "milk"
    #expect(fixture.model.visible.count == 1)
    #expect(fixture.model.visible.first?.thought?.tags == ["work"])
  }

  @Test func newThoughtStaysVisibleUnderFilter() async throws {
    let fixture = try ListFixture()
    try fixture.addText("one", daysAgo: 2, tags: ["agent"])
    try fixture.reload()
    fixture.model.strip.select("agent")
    fixture.model.start()
    defer { fixture.model.panelDidHide() }
    #expect(fixture.input.picked == ["agent"])
    fixture.input.unpick("agent")
    fixture.input.text = "plain thought"
    await fixture.input.submit()
    try fixture.reload()
    #expect(fixture.model.visible.count == 2)
    fixture.model.strip.select(nil)
    fixture.model.strip.select("agent")
    #expect(fixture.model.visible.count == 1)
  }

  @Test func refreshDropsRowsThatStoppedMatchingButNotTheOneBeingEdited() throws {
    let fixture = try ListFixture()
    let first = try fixture.addText("one", daysAgo: 3, tags: ["agent"])
    let second = try fixture.addText("two", daysAgo: 2, tags: ["agent"])
    let third = try fixture.addText("three", daysAgo: 1, tags: ["agent"])
    try fixture.reload()
    let model = fixture.model
    model.strip.select("agent")
    model.select(second.file.lastPathComponent, extend: false)
    try fixture.retag(second, to: [])
    try fixture.reload()
    #expect(
      model.visible.map(\.fileName) == [first, third].map { $0.file.lastPathComponent })
    #expect(model.selection == [first.file.lastPathComponent])

    model.perform(.edit)
    try fixture.retag(first, to: [])
    try fixture.reload()
    #expect(model.visible.count == 2)
    model.perform(.cancelEdit)
    #expect(model.visible.map(\.fileName) == [third.file.lastPathComponent])
    #expect(model.selection == [third.file.lastPathComponent])
  }

  @Test func pickHashtagInSearch() async throws {
    let fixture = try ListFixture()
    try fixture.addText("fix the build", daysAgo: 2, tags: ["agent"])
    try fixture.addText("fix the sink", daysAgo: 1, tags: ["home"])
    try fixture.reload()
    fixture.model.focus = .search
    fixture.model.query = "#ag fix"
    #expect(fixture.model.strip.hashPrefix == "ag")
    #expect(fixture.model.visible.count == 1)
    fixture.model.perform(.pickHashtag)
    #expect(fixture.model.strip.selected == ["agent"])
    #expect(fixture.model.query == "fix")
    #expect(fixture.model.strip.hashPrefix == nil)
    #expect(fixture.model.visible.count == 1)
  }

  private func hashSearchFixture() throws -> ListFixture {
    let fixture = try ListFixture()
    try fixture.addText("launch plan", daysAgo: 2, tags: ["project"])
    try fixture.addText("launch party", daysAgo: 1, tags: ["personal"])
    try fixture.reload()
    fixture.model.focus = .search
    fixture.model.query = "#p launch"
    return fixture
  }

  @Test func clickingATabDuringHashSearchSelectsItAndKeepsTheRestOfTheQuery() throws {
    let model = try hashSearchFixture().model
    model.pick("project", .click)
    #expect(model.strip.selected == ["project"])
    #expect(model.query == "launch")
    #expect(model.strip.hashPrefix == nil)
  }

  @Test func clickingTheOnlySelectedTabDuringHashSearchKeepsItSelected() throws {
    let model = try hashSearchFixture().model
    model.strip.select("project")
    model.pick("project", .click)
    #expect(model.strip.selected == ["project"])
    #expect(model.query == "launch")
  }

  @Test func commandClickingDuringHashSearchAddsTheLabelAndDropsTheToken() throws {
    let model = try hashSearchFixture().model
    model.strip.select("project")
    model.pick("personal", .command)
    #expect(model.strip.selected == ["project", "personal"])
    #expect(model.query == "launch")
  }

  @Test func commandClickingTheSelectedLabelDuringHashSearchKeepsItAndDropsTheToken() throws {
    let model = try hashSearchFixture().model
    model.strip.select("project")
    model.pick("project", .command)
    #expect(model.strip.selected == ["project"])
    #expect(model.query == "launch")
  }

  @Test func backToAllDuringHashSearchClearsTheSelectionAndDropsTheToken() throws {
    let model = try hashSearchFixture().model
    model.strip.select("project")
    model.perform(.backToAll)
    #expect(model.strip.selected.isEmpty)
    #expect(model.query == "launch")
  }

  @Test func clickingAllDuringHashSearchClearsTheSelectionAndDropsTheToken() throws {
    let model = try hashSearchFixture().model
    model.strip.select("project")
    model.pick(nil, .click)
    #expect(model.strip.selected.isEmpty)
    #expect(model.query == "launch")
  }

  @Test func clickingTheOnlySelectedTabWithoutHashSearchClearsTheFilter() throws {
    let model = try hashSearchFixture().model
    model.query = "launch"
    model.strip.select("project")
    model.pick("project", .click)
    #expect(model.strip.selected.isEmpty)
    #expect(model.query == "launch")
  }

  @Test func clearHashtagKeepsTheRestOfTheQuery() throws {
    let fixture = try ListFixture()
    try fixture.addText("fix", daysAgo: 1, tags: ["agent"])
    try fixture.reload()
    fixture.model.query = "#ag fix"
    fixture.model.perform(.clearHashtag)
    #expect(fixture.model.query == "fix")
    #expect(fixture.model.strip.selected == [])
  }

  @Test func backToAllClearsTheSelection() throws {
    let fixture = try ListFixture()
    try fixture.addText("fix", daysAgo: 1, tags: ["agent"])
    try fixture.reload()
    fixture.model.strip.select("agent")
    fixture.model.perform(.backToAll)
    #expect(fixture.model.strip.selected == [])
  }

  @Test func stepLabelCommandSteps() throws {
    let fixture = try ListFixture()
    try fixture.addText("fix", daysAgo: 1, tags: ["agent", "work"])
    try fixture.reload()
    fixture.model.perform(.stepLabel(1))
    #expect(fixture.model.strip.selected == ["agent"])
    fixture.model.perform(.stepLabel(-1))
    #expect(fixture.model.strip.selected == [])
  }

  @Test func emptyFilterSaysSo() throws {
    let fixture = try ListFixture()
    let only = try fixture.addText("fix", daysAgo: 1, tags: ["agent"])
    try fixture.reload()
    fixture.model.strip.select("agent")
    #expect(fixture.model.emptyFilterMessage == nil)
    fixture.model.strip.select(nil)
    try fixture.retag(only, to: [])
    try fixture.reload()
    fixture.model.strip.select("agent")
    #expect(fixture.model.visible.isEmpty)
    #expect(fixture.model.emptyFilterMessage == "No thoughts in agent")
  }

  @Test func controlTabStepsUnlessEditing() {
    for focus in [Focus.input, .list, .search] {
      let forward = KeyRouter.command(
        for: KeyStroke(key: .tab, modifiers: .control), focus: focus, overlay: .none,
        inputIsEmpty: true, hasAttachment: false, labelIsSelected: false,
        hashtagIsActive: false)
      let back = KeyRouter.command(
        for: KeyStroke(key: .tab, modifiers: [.control, .shift]), focus: focus, overlay: .none,
        inputIsEmpty: true, hasAttachment: false, labelIsSelected: false,
        hashtagIsActive: false)
      #expect(forward == .stepLabel(1))
      #expect(back == .stepLabel(-1))
    }
    #expect(
      KeyRouter.command(
        for: KeyStroke(key: .tab, modifiers: .control), focus: .edit, overlay: .none,
        inputIsEmpty: true, hasAttachment: false, labelIsSelected: false,
        hashtagIsActive: false) == nil)
  }

  private func scrolledImage(
    of fixture: ListFixture, appearance: NSAppearance.Name, name: String,
    then change: (() -> Void)? = nil
  ) async throws -> NSBitmapImageRep {
    let defaults = try Throwaway.defaults()
    let size = ListSnapshotTests.panelSize
    let hosting = NSHostingView(
      rootView: PanelRootView(
        preferences: Preferences(defaults: defaults), list: fixture.model, input: fixture.input
      ).background(Color(nsColor: .windowBackgroundColor)))
    hosting.appearance = NSAppearance(named: appearance)
    hosting.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(
      contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: true)
    window.contentView = hosting
    window.appearance = NSAppearance(named: appearance)
    hosting.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(400))
    if let change {
      change()
      try await Task.sleep(for: .milliseconds(400))
    }
    hosting.layoutSubtreeIfNeeded()
    let url = try SnapshotRenderer.render(view: hosting, name: name)
    window.contentView = nil
    return try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func stripSnapshot(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let none = try ListFixture()
    try none.addText("No labels here", daysAgo: 1)
    try none.reload()
    #expect(!none.model.strip.isShown)
    let hidden = try ListSnapshotTests.image(
      of: none.model, input: none.input, appearance: appearance, name: "strip-hidden-\(suffix)")

    let fixture = try ListFixture()
    let names = (1...15).map { "label\($0)" }
    for (offset, name) in names.enumerated() {
      try fixture.addText("Thought \(name)", daysAgo: Double(offset + 1), tags: [name])
    }
    try fixture.addText("Ask the team", daysAgo: 0.5)
    try fixture.reload()
    #expect(fixture.model.strip.isShown)
    fixture.model.strip.select("label10")
    let shown = try await scrolledImage(
      of: fixture, appearance: appearance, name: "strip-scrolled-\(suffix)")
    #expect(shown.tiffRepresentation != hidden.tiffRepresentation)
    await ListFixture.settle()
  }

  @Test func stripSnapshotShortAndTyped() async throws {
    let fixture = try ListFixture()
    try fixture.addText("fix the build", daysAgo: 2, tags: ["agent"])
    try fixture.addText(
      "fix the sink", daysAgo: 1, tags: ["home", "an extremely long label name that is cut off"])
    try fixture.reload()
    fixture.model.strip.toggle("agent")
    fixture.model.strip.toggle("home")
    _ = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: .aqua, name: "strip-two-light")
    fixture.model.strip.select(nil)
    fixture.model.query = "#a"
    _ = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: .aqua, name: "strip-hash-light")
    await ListFixture.settle()
  }

  @Test func hashPrefixFollowsALabelThatAppearsLater() throws {
    let fixture = try ListFixture()
    try fixture.addText("fix", daysAgo: 2, tags: ["agent"])
    try fixture.reload()
    fixture.model.query = "#new fix"
    #expect(fixture.model.strip.hashPrefix == nil)
    try fixture.addText("later", daysAgo: 1, tags: ["new"])
    try fixture.reload()
    #expect(fixture.model.strip.hashPrefix == "new")
    #expect(fixture.model.searchText == "fix")
    #expect(fixture.model.strip.activeNames == ["new"])
  }

  @Test func stepLabelDoesNothingWhileAHashtagIsActive() throws {
    let fixture = try ListFixture()
    try fixture.addText("fix", daysAgo: 1, tags: ["agent", "work"])
    try fixture.reload()
    fixture.model.query = "#ag"
    fixture.model.perform(.stepLabel(1))
    #expect(fixture.model.strip.selected == [])
    fixture.model.query = ""
    fixture.model.perform(.stepLabel(1))
    #expect(fixture.model.strip.selected == ["agent"])
  }

  @Test func reorderTargetFollowsThePointer() {
    let names = ["a", "b", "c"]
    let frames: [String: CGRect] = [
      "a": CGRect(x: 0, y: 0, width: 50, height: 24),
      "b": CGRect(x: 50, y: 0, width: 50, height: 24),
      "c": CGRect(x: 100, y: 0, width: 50, height: 24),
    ]
    #expect(StripReorder.index(at: 60, frames: frames, names: names) == 1)
    #expect(StripReorder.index(at: -20, frames: frames, names: names) == 0)
    #expect(StripReorder.index(at: 400, frames: frames, names: names) == 2)
    #expect(StripReorder.index(at: 10, frames: [:], names: names) == nil)
  }

  @Test func stripRegistersNoDropTypeSoPanelDropsStillSave() async throws {
    let fixture = try ListFixture()
    try fixture.addText("fix", daysAgo: 1, tags: ["agent", "work"])
    try fixture.reload()
    let defaults = try Throwaway.defaults()
    let hosting = NSHostingView(
      rootView: PanelRootView(
        preferences: Preferences(defaults: defaults), list: fixture.model, input: fixture.input))
    hosting.frame = CGRect(origin: .zero, size: ListSnapshotTests.panelSize)
    let window = NSWindow(
      contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: true)
    window.contentView = DropDestinationView(content: hosting)
    hosting.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(300))
    let registered = PanelHarness.views(of: NSView.self, in: hosting)
      .filter { !$0.registeredDraggedTypes.isEmpty && !($0 is NSTextView) }
    #expect(registered.isEmpty)
    #expect(hosting.registeredDraggedTypes.isEmpty)
    window.contentView = nil

    let board = Throwaway.pasteboard()
    board.clearContents()
    board.setString("dragged in from another app", forType: .string)
    #expect(fixture.input.drop(board))
    await ListFixture.settle()
    try fixture.reload()
    #expect(
      fixture.model.entries.contains {
        $0.thought?.content == .text("dragged in from another app")
      })
  }

  @Test func stripScrollsBackToAll() async throws {
    let fixture = try ListFixture()
    for number in 1...15 {
      try fixture.addText("Thought \(number)", daysAgo: Double(number), tags: ["label\(number)"])
    }
    try fixture.reload()
    fixture.model.strip.select("label12")
    _ = try await scrolledImage(
      of: fixture, appearance: .aqua, name: "strip-all-light",
      then: { fixture.model.strip.select(nil) })
  }

  @Test func aMenuPickDuringHashSearchScrollsThePickedTabIntoView() async throws {
    let fixture = try ListFixture()
    for number in 1...10 {
      try fixture.addText("First \(number)", daysAgo: Double(number), tags: ["alpha\(number)"])
      try fixture.addText("Second \(number)", daysAgo: Double(number), tags: ["bravo\(number)"])
    }
    try fixture.reload()
    let list = fixture.model
    let last = try #require(list.strip.names.last)
    let defaults = try Throwaway.defaults()
    let hosting = NSHostingView(
      rootView: PanelRootView(
        preferences: Preferences(defaults: defaults), list: list, input: fixture.input))
    hosting.frame = CGRect(origin: .zero, size: ListSnapshotTests.panelSize)
    let window = NSWindow(
      contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: true)
    window.contentView = hosting
    hosting.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(400))

    list.query = "#\(last.prefix(5))"
    try await Task.sleep(for: .milliseconds(400))
    hosting.layoutSubtreeIfNeeded()
    let narrowed = try #require(Self.overflowingStrip(in: hosting)?.documentView?.frame.width)
    list.openLabelMenu()
    try await Task.sleep(for: .milliseconds(400))
    list.pickLabel(last, .click)
    try await Task.sleep(for: .milliseconds(600))
    hosting.layoutSubtreeIfNeeded()

    #expect(list.query.isEmpty)
    #expect(list.strip.selected == [last])
    let strip = try #require(Self.overflowingStrip(in: hosting))
    let content = try #require(strip.documentView).frame.width
    #expect(content > narrowed)
    #expect(abs(strip.contentView.bounds.maxX - content) < 1)
    window.contentView = nil
  }

  private static func overflowingStrip(in view: NSView) -> NSScrollView? {
    PanelHarness.views(of: NSScrollView.self, in: view).first {
      ($0.documentView?.frame.width ?? 0) > $0.bounds.width + 1
        && ($0.documentView?.frame.height ?? .infinity) <= $0.bounds.height + 1
    }
  }
}

@MainActor
struct LabelManagementTests {
  @Test func renameKeepsThePositionAndTheSelection() {
    var saved: [[String]] = []
    let strip = LabelStripModel(
      names: ["a", "agent", "z"], store: LabelStripStore(load: { [] }, save: { saved.append($0) }))
    strip.select("agent")
    strip.apply(.rename(from: "agent", to: "bots"))
    #expect(strip.names == ["a", "bots", "z"])
    #expect(strip.selected == ["bots"])
    #expect(saved.last == ["a", "bots", "z"])
  }

  @Test func mergeDropsTheSourceAndSendsTheStripBackToAll() {
    let strip = LabelStripModel(names: ["agent", "work"])
    strip.select("agent")
    strip.apply(.rename(from: "agent", to: "work"))
    #expect(strip.names == ["work"])
    #expect(strip.selected == [])
  }

  @Test func deleteDropsTheLabelAndKeepsOtherSelections() {
    let strip = LabelStripModel(names: ["agent", "work", "home"])
    strip.select("agent")
    strip.toggle("home")
    strip.apply(.delete("agent"))
    #expect(strip.names == ["work", "home"])
    #expect(strip.selected == ["home"])
  }

  @Test func menuItemsCarryTheSelectedLabelOnlyWhenThereIsOne() {
    let thought = ActionCatalogTests.thought()
    let own: (ActionItem) -> Bool = {
      ["filterByLabel", "newLabel", "renameLabel", "deleteLabel"].contains($0.id)
    }
    let one = ActionCatalog.items(
      for: [thought], labels: LabelMenu(selected: "agent", canFilter: true))
    #expect(
      one.filter(own).map(\.title) == [
        "Filter by label…", "New label…", "Rename \u{201C}agent\u{201D}…",
        "Delete \u{201C}agent\u{201D}",
      ])
    #expect(one.last?.id == "delete")
    let none = ActionCatalog.items(for: [thought], labels: LabelMenu(selected: nil))
    #expect(none.filter(own).map(\.title) == ["New label…"])
    #expect(!ActionCatalog.items(for: [thought]).contains(where: own))
  }

  @Test func suppressionIsPerKeyAndCounted() throws {
    let strip = LabelStripModel(names: ["keep"])
    let old = thoughtEntry("a", tags: ["agent", "work", "keep"])
    strip.suppress("agent")
    strip.suppress("work")
    strip.release("agent")
    strip.refresh(from: [old])
    #expect(strip.names == ["keep", "agent"])
    strip.suppress("agent")
    strip.suppress("agent")
    strip.release("agent")
    strip.refresh(from: [old])
    #expect(strip.names == ["keep"])
    strip.release("agent")
    strip.release("work")
    strip.refresh(from: [old])
    #expect(strip.names == ["keep", "agent", "work"])
  }

  @Test func rollingBackOneEditKeepsTheOther() {
    let strip = LabelStripModel(names: ["a", "b", "c"])
    let first = strip.apply(.rename(from: "a", to: "x"))
    strip.apply(.delete("b"))
    if let first { strip.perform(first) }
    #expect(strip.names == ["a", "c"])
  }

  @Test func undoingADeleteReinsertsAtTheOldIndexAndSelection() {
    let strip = LabelStripModel(names: ["a", "b", "c"])
    strip.select("b")
    let back = strip.apply(.delete("b"))
    strip.move("c", to: 0)
    #expect(strip.names == ["c", "a"])
    if let back { strip.perform(back) }
    #expect(strip.names == ["c", "b", "a"])
    #expect(strip.selected == ["b"])
  }

  private func thoughtEntry(_ name: String, tags: [String]) -> ThoughtEntry {
    .thought(
      Thought(
        id: ThoughtID(rawValue: name)!, created: ListFixture.now, content: .text(name), tags: tags,
        file: URL(fileURLWithPath: "/tmp/\(name).md"),
        version: FileVersion(modified: ListFixture.now, size: 1)))
  }
}

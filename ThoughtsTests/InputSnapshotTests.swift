import AppKit
import SwiftUI
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct InputSnapshotTests {
  static func attach(_ fixture: ListFixture) throws {
    let board = Throwaway.pasteboard()
    board.clearContents()
    board.setData(try ListFixture.png(), forType: .png)
    #expect(fixture.input.takeImage(from: board))
  }

  static func seed(_ fixture: ListFixture) async throws {
    try fixture.addText("Renew car registration", daysAgo: 4.01, done: true)
    try fixture.addScreenshot(note: "Reword the empty state", daysAgo: 3)
    try fixture.addText("Ask the team for the staging API key", daysAgo: 2.5)
    try fixture.addText("Should the empty state link to the import docs?", daysAgo: 0.1)
    try fixture.reload()
    for case .thought(let thought) in fixture.model.visible {
      if let url = thought.imageFileURL { _ = await ThumbnailLoader.load(url) }
    }
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func inputWithAnAttachment(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    try await Self.seed(fixture)
    fixture.input.text = "Toast overlaps the header at 390px"
    let plain = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-typing-\(suffix)")
    try Self.attach(fixture)
    let attached = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-with-image-\(suffix)")
    #expect(SnapshotTests.colorCount(of: attached) != SnapshotTests.colorCount(of: plain))
    await ListFixture.settle()
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func editInPlace(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    try await Self.seed(fixture)
    let target = try #require(
      fixture.model.visible.compactMap(\.thought).first {
        $0.content == .text("Ask the team for the staging API key")
      })
    let before = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "list-for-edit-\(suffix)")
    fixture.model.select(target.file.lastPathComponent, extend: false)
    fixture.model.perform(.edit)
    #expect(fixture.model.focus == .edit)
    fixture.model.editText = "Ask the team for the staging and prod keys"
    let editing = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "edit-in-place-\(suffix)")
    #expect(SnapshotTests.colorCount(of: editing) != SnapshotTests.colorCount(of: before))
    await ListFixture.settle()
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func searchResultsWithAClearedThought(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture(
      recognizer: StubRecognizer("Staging deploy finished, all green"))
    defer { withExtendedLifetime(fixture) {} }
    try fixture.addText(
      "Rotate the staging DB password", daysAgo: 12, done: true,
      source: Source(app: "Terminal", window: "ssh staging-db"))
    _ = try fixture.store.clearDone()
    try fixture.addScreenshot(
      note: "Reword the staging empty state", daysAgo: 3,
      source: Source(app: "Safari", url: URL(string: "https://staging.acme.dev/projects")))
    try fixture.addText(
      "Ask the team for the staging API key", daysAgo: 2.5,
      source: Source(app: "Slack", window: "#infra"))
    try fixture.addText("Renew car registration", daysAgo: 2)
    try fixture.reload()
    for case .thought(let thought) in fixture.model.visible {
      if let url = thought.imageFileURL { _ = await ThumbnailLoader.load(url) }
    }
    let plain = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "list-for-search-\(suffix)")
    fixture.model.query = "staging"
    #expect(fixture.model.visible.count == 3)
    #expect(fixture.model.visible.contains { $0.isCleared })
    #expect(fixture.model.imageExcerpts.values.contains { $0.contains("Staging deploy") })
    let results = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "search-results-\(suffix)")
    #expect(SnapshotTests.colorCount(of: results) != SnapshotTests.colorCount(of: plain))
    await ListFixture.settle()
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func dropTarget(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    try fixture.reload()
    let idle = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "list-for-drop-\(suffix)")
    fixture.input.isDropTargeted = true
    let targeted = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance, name: "drop-target-\(suffix)"
    )
    #expect(SnapshotTests.colorCount(of: targeted) != SnapshotTests.colorCount(of: idle))
    await ListFixture.settle()
  }

  static let labelNames = ["agent", "work", "home", "design", "pricing", "competitors"]
  static let longNames = (1...7).map { "a-label-name-too-long-for-the-cap-of-140-points-\($0)" }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func inputWithLabels(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    try await Self.seed(fixture)
    for name in Self.labelNames { fixture.model.strip.add(name) }
    let rest = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-label-rest-\(suffix)")
    fixture.input.pick("agent")
    fixture.input.pick("work")
    fixture.input.text = "Toast overlaps the header at 390px"
    let two = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-label-two-\(suffix)")
    #expect(SnapshotTests.colorCount(of: two) != SnapshotTests.colorCount(of: rest))
    for name in Self.longNames { fixture.model.strip.add(name) }
    fixture.input.unpick("agent")
    fixture.input.unpick("work")
    for name in Self.longNames { fixture.input.pick(name) }
    fixture.input.text = (1...5).map { "Line \($0) of a long thought" }.joined(separator: "\n")
    let wrapped = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-label-wrap-\(suffix)")
    #expect(SnapshotTests.colorCount(of: wrapped) != SnapshotTests.colorCount(of: two))
    await ListFixture.settle()
  }

  @Test func wrappedLabelsAndFiveLinesMakeFourLabelRows() throws {
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    for name in Self.longNames { fixture.model.strip.add(name) }
    for name in Self.longNames { fixture.input.pick(name) }
    fixture.input.text = (1...5).map { "Line \($0)" }.joined(separator: "\n")
    let box = InputView.height(
      picked: fixture.input.picked, text: fixture.input.text,
      width: PanelController.width - 24)
    #expect(box == 114 + 5 * InputField.lineHeight)
    let rest = InputView.height(picked: [], text: "", width: PanelController.width - 24)
    #expect(rest == InputView.boxHeight)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func hashtagPopup(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    try fixture.addText("fix the build", daysAgo: 2, tags: ["agent"])
    try fixture.addText("fix the sink", daysAgo: 1, tags: ["agency", "home"])
    try fixture.reload()
    #expect(fixture.model.strip.names.count == 3)
    fixture.input.text = "Cap #ag"
    fixture.input.caret = 7
    #expect(fixture.input.suggestion?.names == ["agency", "agent"])
    let open = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-popup-\(suffix)")
    fixture.input.moveHighlight(2)
    let make = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-popup-make-\(suffix)")
    #expect(
      make.representation(using: .png, properties: [:])
        != open.representation(using: .png, properties: [:]))
    fixture.input.closeSuggestion()
    let closed = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-popup-closed-\(suffix)")
    #expect(SnapshotTests.colorCount(of: open) != SnapshotTests.colorCount(of: closed))
    await ListFixture.settle()
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func hashtagPopupScrollsPastEightRows(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    for number in 1...12 { fixture.model.strip.add("agent-\(number)") }
    fixture.input.text = "Cap #ag"
    fixture.input.caret = 7
    #expect(fixture.input.suggestion?.names.count == 12)
    fixture.input.moveHighlight(10)
    let image = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "input-popup-many-\(suffix)")
    #expect(SnapshotTests.colorCount(of: image) > 1)
    await ListFixture.settle()
  }
}

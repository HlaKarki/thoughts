import AppKit
import SwiftUI
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct LabelNameSnapshotTests {
  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func nameFieldStates(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    try fixture.addText("Renew car registration", daysAgo: 4, tags: ["agent", "work"])
    try fixture.reload()
    let model = fixture.model

    model.perform(.newLabel)
    let field = try #require(model.nameField)
    #expect(field.note == nil)
    let blank = try ListSnapshotTests.image(
      of: model, input: fixture.input, appearance: appearance, name: "label-name-new-\(suffix)")

    field.text = "ideas"
    let typed = try ListSnapshotTests.image(
      of: model, input: fixture.input, appearance: appearance, name: "label-name-typed-\(suffix)")
    #expect(SnapshotTests.colorCount(of: typed) != SnapshotTests.colorCount(of: blank))

    field.text = "a b"
    #expect(field.note == "Label names can't have spaces")
    let bad = try ListSnapshotTests.image(
      of: model, input: fixture.input, appearance: appearance, name: "label-name-bad-\(suffix)")
    #expect(SnapshotTests.colorCount(of: bad) != SnapshotTests.colorCount(of: typed))
    model.perform(.nameClose)

    model.perform(.renameLabel("agent"))
    let rename = try #require(model.nameField)
    _ = try ListSnapshotTests.image(
      of: model, input: fixture.input, appearance: appearance, name: "label-name-rename-\(suffix)")

    rename.text = "work"
    #expect(rename.note == "work exists. Press ↵ to merge.")
    _ = try ListSnapshotTests.image(
      of: model, input: fixture.input, appearance: appearance, name: "label-name-merge-\(suffix)")
    await ListFixture.settle()
  }
}

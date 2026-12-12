import AppKit
import SwiftUI
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct LabelPickerSnapshotTests {
  static func size(of picker: LabelPickerModel, in fixture: ListFixture) -> CGSize {
    NSHostingView(rootView: LabelPicker(list: fixture.model, picker: picker)).fittingSize
  }

  static func cardHeight(rows: Int) -> CGFloat {
    let list = CGFloat(rows) * PopupMetrics.rowHeight
    let field: CGFloat = 36
    let separator: CGFloat = 1
    let padding: CGFloat = 12
    return padding + list + separator + field
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func pickerForRows(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    try fixture.addText("Renew car registration", daysAgo: 4, tags: ["agent", "data"])
    try fixture.addText("Ask the team for the staging API key", daysAgo: 3, tags: ["agent"])
    try fixture.reload()
    fixture.model.strip.add("alpha")
    fixture.model.selection = fixture.model.visible.map(\.fileName)
    fixture.model.focus = .list
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    #expect(LabelPickerTests.states(picker) == ["agent": .on, "data": .mixed, "alpha": .off])
    let size = Self.size(of: picker, in: fixture)
    #expect(size.width == 236)
    #expect(size.height == Self.cardHeight(rows: 3))
    let plain = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "picker-rows-\(suffix)")
    picker.query = "a"
    #expect(picker.items.last == PickerItem(name: "a", state: .off, isMake: true))
    let make = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "picker-rows-make-\(suffix)")
    #expect(SnapshotTests.colorCount(of: make) != SnapshotTests.colorCount(of: plain))
    await ListFixture.settle()
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func pickerForTheInput(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    try await InputSnapshotTests.seed(fixture)
    fixture.model.strip.add("agent")
    fixture.model.strip.add("home")
    fixture.input.pick("agent")
    fixture.input.text = "Toast overlaps the header at 390px"
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    #expect(fixture.model.focus == .picker)
    #expect(LabelPickerTests.states(picker) == ["agent": .on, "home": .off])
    _ = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "picker-input-\(suffix)")
    await ListFixture.settle()
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func pickerScrollsPastEightRows(_ appearance: NSAppearance.Name) async throws {
    let suffix = appearance == .aqua ? "light" : "dark"
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    for number in 1...12 { fixture.model.strip.add("agent-\(number)") }
    fixture.input.pick("agent-2")
    fixture.model.perform(.openLabels)
    let picker = try #require(fixture.model.picker)
    #expect(picker.items.count == 12)
    #expect(Self.size(of: picker, in: fixture).height == Self.cardHeight(rows: 8))
    picker.moveHighlight(10)
    let image = try ListSnapshotTests.image(
      of: fixture.model, input: fixture.input, appearance: appearance,
      name: "picker-many-\(suffix)")
    #expect(SnapshotTests.colorCount(of: image) > 1)
    await ListFixture.settle()
  }
}

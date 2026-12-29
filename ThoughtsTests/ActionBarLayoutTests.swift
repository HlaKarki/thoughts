import AppKit
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct ActionBarLayoutTests {
  struct Case: Sendable, CustomTestStringConvertible {
    let name: String
    let focus: Focus
    let hasEntries: Bool
    let inputIsEmpty: Bool
    let width: CGFloat
    let hints: [[String]]
    var suggestion = false
    var hasAttachment = false
    var hashtagInSearch = false
    var labelSelected = false
    var hasLabels = false
    var testDescription: String { name }
  }

  nonisolated static let cases = [
    Case(
      name: "input with text and entries", focus: .input, hasEntries: true, inputIsEmpty: false,
      width: 360,
      hints: [["Add", "↵"], ["Label", "⌘L"], ["Search", "⌘F"], ["Hide", "esc"]]),
    Case(
      name: "input with text and no entries", focus: .input, hasEntries: false,
      inputIsEmpty: false, width: 360,
      hints: [["Add", "↵"], ["Label", "⌘L"], ["Hide", "esc"]]),
    Case(
      name: "image attached", focus: .input, hasEntries: true, inputIsEmpty: false, width: 360,
      hints: [["Add", "↵"], ["Label", "⌘L"], ["Remove image", "esc"]], hasAttachment: true),
    Case(
      name: "empty input with entries", focus: .input, hasEntries: true, inputIsEmpty: true,
      width: 360, hints: [["Select", "↑"], ["Label", "⌘L"], ["Search", "⌘F"], ["Hide", "esc"]]),
    Case(
      name: "empty input and no entries", focus: .input, hasEntries: false, inputIsEmpty: true,
      width: 360, hints: [["Label", "⌘L"], ["Hide", "esc"]]),
    Case(
      name: "list", focus: .list, hasEntries: true, inputIsEmpty: true, width: 620,
      hints: [
        ["Copy", "⌘C"], ["Edit", "↵"], ["Done", "⌘↵"], ["Actions", "⌘K"], ["Back", "esc"],
      ]),
    Case(
      name: "edit", focus: .edit, hasEntries: true, inputIsEmpty: true, width: 360,
      hints: [["Save", "↵"], ["New line", "⇧↵"], ["Cancel", "esc"]]),
    Case(
      name: "menu", focus: .menu, hasEntries: true, inputIsEmpty: true, width: 360,
      hints: [["Run", "↵"], ["Close", "esc"]]),
    Case(
      name: "picker", focus: .picker, hasEntries: true, inputIsEmpty: true, width: 360,
      hints: [["Pick", "↵"], ["Pick more", "⌘↵"], ["Close", "esc"]]),
    Case(
      name: "label menu", focus: .labelMenu, hasEntries: true, inputIsEmpty: true, width: 360,
      hints: [["Pick", "↵"], ["Pick more", "⌘↵"], ["Close", "esc"]]),
    Case(
      name: "empty input with labels", focus: .input, hasEntries: true, inputIsEmpty: true,
      width: 360,
      hints: [["Select", "↑"], ["Filter", "⇧⌘L"], ["Search", "⌘F"], ["Hide", "esc"]],
      hasLabels: true),
    Case(
      name: "empty input with a label selected", focus: .input, hasEntries: true,
      inputIsEmpty: true, width: 360,
      hints: [["Select", "↑"], ["Filter", "⇧⌘L"], ["Search", "⌘F"], ["All", "esc"]],
      labelSelected: true, hasLabels: true),
    Case(
      name: "empty input under a label with no thoughts", focus: .input, hasEntries: false,
      inputIsEmpty: true, width: 360, hints: [["Filter", "⇧⌘L"], ["All", "esc"]],
      labelSelected: true, hasLabels: true),
    Case(
      name: "typed input with labels", focus: .input, hasEntries: true, inputIsEmpty: false,
      width: 360, hints: [["Add", "↵"], ["Label", "⌘L"], ["Search", "⌘F"], ["Hide", "esc"]],
      hasLabels: true),
    Case(
      name: "image attached with labels", focus: .input, hasEntries: true, inputIsEmpty: true,
      width: 360, hints: [["Add", "↵"], ["Label", "⌘L"], ["Remove image", "esc"]],
      hasAttachment: true, hasLabels: true),
    Case(
      name: "search", focus: .search, hasEntries: true, inputIsEmpty: true, width: 360,
      hints: [["Select", "↓"], ["Clear", "esc"]]),
    Case(
      name: "hashtag popup", focus: .input, hasEntries: true, inputIsEmpty: false, width: 360,
      hints: [["Pick", "⇥"], ["Move", "↑↓"], ["Save as typed", "↵"]], suggestion: true),
    Case(
      name: "hashtag popup over an attachment", focus: .input, hasEntries: true,
      inputIsEmpty: false, width: 360,
      hints: [["Pick", "⇥"], ["Move", "↑↓"], ["Save as typed", "↵"]], suggestion: true,
      hasAttachment: true),
    Case(
      name: "hashtag in search", focus: .search, hasEntries: true, inputIsEmpty: true, width: 360,
      hints: [["Pick", "⇥"], ["Results", "↵"], ["Clear", "esc"]], hashtagInSearch: true),
    Case(
      name: "hashtag in search with the input focused", focus: .input, hasEntries: true,
      inputIsEmpty: true, width: 360,
      hints: [["Select", "↑"], ["Label", "⌘L"], ["Search", "⌘F"], ["Clear", "esc"]],
      hashtagInSearch: true),
    Case(
      name: "a label selected with the input focused", focus: .input, hasEntries: true,
      inputIsEmpty: true, width: 360,
      hints: [["Select", "↑"], ["Label", "⌘L"], ["Search", "⌘F"], ["All", "esc"]],
      labelSelected: true),
    Case(
      name: "hashtag in search over a selected label", focus: .input, hasEntries: true,
      inputIsEmpty: true, width: 360,
      hints: [["Select", "↑"], ["Label", "⌘L"], ["Search", "⌘F"], ["Clear", "esc"]],
      hashtagInSearch: true, labelSelected: true),
    Case(
      name: "image attached over a selected label", focus: .input, hasEntries: true,
      inputIsEmpty: false, width: 360,
      hints: [["Add", "↵"], ["Label", "⌘L"], ["Remove image", "esc"]], hasAttachment: true,
      labelSelected: true),
  ]

  static let hintSpacing = 14

  @Test(arguments: cases)
  func everyHintKeepsItsFullWidthWhenTheBarHasRoom(_ item: Case) throws {
    let bar = ActionBar(
      focus: item.focus, hasEntries: item.hasEntries, inputIsEmpty: item.inputIsEmpty,
      hasAttachment: item.hasAttachment, suggestion: item.suggestion,
      hashtagInSearch: item.hashtagInSearch, labelSelected: item.labelSelected,
      hasLabels: item.hasLabels)
    let actual = try Self.inkWidth(of: bar, width: item.width)
    let reference = HStack(spacing: CGFloat(Self.hintSpacing)) {
      ForEach(item.hints, id: \.self) { hint in
        KeyHint(label: LocalizedStringKey(hint[0]), key: hint[1])
      }
    }
    .padding(.horizontal, 4)
    #expect(NSHostingView(rootView: reference).fittingSize.width <= item.width - 24)
    let aligned = reference.frame(maxWidth: .infinity, alignment: .trailing)
    let expected = try Self.inkWidth(of: aligned, width: item.width)
    #expect(abs(actual - expected) <= 2, "bar \(actual) px, reference \(expected) px")
  }

  @Test(arguments: ["That image file isn't there anymore", ListModel.message(for: .noTrash(""))])
  func aFeedbackLineKeepsItsFullWidth(_ text: String) throws {
    let bar = Self.bar(saying: Feedback(kind: .message, text: text))
    let narrow = try Self.inkWidth(of: bar, width: 360)
    let wide = try Self.inkWidth(of: bar, width: 1200)
    #expect(narrow == wide)
  }

  @Test(arguments: [KeyCommand.cut, .delete])
  func removingSeveralThoughtsSaysInFullHowToUndoIt(_ command: KeyCommand) async throws {
    let rig = try UndoTests.rig()
    let model = rig.fixture.model
    for day in 1...12 { try rig.fixture.addText("thought \(day)", daysAgo: Double(day)) }
    try rig.fixture.reload()
    model.selection = model.visible.map(\.fileName)
    rig.actions.perform(command)
    await rig.actions.pending?.value
    let feedback = try #require(model.feedback)
    #expect(feedback.text.contains("12"))
    let narrow = try Self.inkWidth(of: Self.bar(saying: feedback), width: 360)
    let wide = try Self.inkWidth(of: Self.bar(saying: feedback), width: 1200)
    #expect(abs(narrow - wide) <= 2, "\(feedback.text) needs \(wide) px and gets \(narrow) px")
  }

  enum LabelStep: CaseIterable { case rename, delete, clearDone }

  @Test(arguments: LabelStep.allCases)
  func aLongLabelNameNeverHidesHowToUndo(_ step: LabelStep) async throws {
    let rig = try UndoTests.rig()
    let label = "weekend-in-the-mountains-with-everyone"
    UndoTests.wired(rig)
    try rig.fixture.addText("pack the tent", daysAgo: 1, done: true, tags: [label])
    try rig.fixture.reload()
    switch step {
    case .rename: await UndoTests.rename(rig, label, to: "trip")
    case .delete: rig.fixture.model.perform(.deleteLabel(label))
    case .clearDone:
      rig.fixture.model.strip.select(label)
      rig.actions.perform(.clearDone)
    }
    await rig.actions.pending?.value
    let feedback = try #require(rig.fixture.model.feedback)
    #expect(feedback.text.contains(label))
    #expect(feedback.text.hasSuffix("Press ⌘Z to undo."))
    let narrow = try Self.lastLetterHeight(of: Self.bar(saying: feedback), width: 360)
    let wide = try Self.lastLetterHeight(of: Self.bar(saying: feedback), width: 1200)
    #expect(abs(narrow - wide) <= 2, "the line ends in \(narrow) px, the full message in \(wide)")
  }

  private static func bar(saying feedback: Feedback) -> ActionBar {
    ActionBar(
      focus: .input, hasEntries: true, inputIsEmpty: false, hasAttachment: false,
      feedback: feedback)
  }

  private static func inkWidth(of view: some View, width: CGFloat) throws -> Int {
    let columns = try inkColumns(of: view, width: width)
    let left = try #require(columns.firstIndex { $0 > 0 })
    let right = try #require(columns.lastIndex { $0 > 0 })
    return right - left
  }

  private static func lastLetterHeight(of view: some View, width: CGFloat) throws -> Int {
    let columns = try inkColumns(of: view, width: width)
    let right = try #require(columns.lastIndex { $0 > 0 })
    return try #require(columns[(right - 7 * SnapshotRenderer.scale)...right].max())
  }

  private static func inkColumns(of view: some View, width: CGFloat) throws -> [Int] {
    let url = try SnapshotRenderer.render(
      view.padding(12), size: CGSize(width: width, height: 40), appearance: .aqua,
      name: "action-bar-layout-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: url) }
    let image = try #require(NSBitmapImageRep(data: Data(contentsOf: url)))
    let background = try #require(image.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB))
    return (0..<image.pixelsWide).map { x in
      (0..<image.pixelsHigh).count { y in
        guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else {
          return false
        }
        let delta =
          abs(color.redComponent - background.redComponent)
          + abs(color.greenComponent - background.greenComponent)
          + abs(color.blueComponent - background.blueComponent)
        return delta > 0.05
      }
    }
  }
}

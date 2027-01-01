import AppKit
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct OtherKeyboardTests {
  typealias Key = PanelHarness.Key

  static func event(_ key: Key, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
    try PanelKeyEquivalentTests.event(
      key.characters, flags, code: try #require(key.code), window: 0)
  }

  @Test(arguments: [
    ("я", "ㅋ", "z", "undo:"), ("ч", "ㅌ", "x", "cut:"), ("с", "ㅊ", "c", "copy:"),
    ("м", "ㅍ", "v", "paste:"), ("ф", "ㅁ", "a", "selectAll:"),
  ])
  func theEditKeysWorkWhenTheKeyboardTypesOtherLetters(
    _ russian: String, _ korean: String, _ letter: Character, _ action: String
  ) throws {
    for text in [russian, korean] {
      let event = try Self.event(.typing(text, on: letter), .command)
      #expect(ThoughtsPanel.editAction(for: event) == Selector((action)), "\(text)")
    }
  }

  @Test func theStandardKeysWorkWhenTheKeyboardTypesOtherLetters() throws {
    for (text, letter) in [("й", "q"), ("р", "h"), ("ь", "m"), ("ц", "w")] as [(String, Character)]
    {
      let event = try Self.event(.typing(text, on: letter), .command)
      #expect(ThoughtsPanel.standardKey(for: event) == .belongsToFrontApp, "\(text)")
    }
    let comma = try Self.event(.typing("б", on: ","), .command)
    #expect(ThoughtsPanel.standardKey(for: comma) == .openSettings)
  }

  @Test func theListAnswersItsLetterShortcutsOnARussianKeyboard() async throws {
    try await PanelHarness.run { harness in
      try harness.fixture.addText("older", daysAgo: 2, tags: ["work"])
      try harness.fixture.addText("newest", daysAgo: 1)
      try harness.fixture.reload()
      try await harness.show()
      await harness.press(.up)
      await harness.press(.typing("ф", on: "a"), .command)
      #expect(harness.list.selection.count == 2)
      await harness.press(.up)
      await harness.press(.typing("л", on: "k"), .command)
      #expect(harness.list.isMenuOpen)
      await harness.press(.typing("л", on: "k"), .command)
      #expect(!harness.list.isMenuOpen)
      await harness.press(.typing("д", on: "l"), .command)
      #expect(harness.list.isPickerOpen)
      await harness.press(.typing("д", on: "l"), .command)
      #expect(!harness.list.isPickerOpen)
      await harness.press(.typing("Д", on: "l"), [.command, .shift])
      #expect(harness.list.isLabelMenuOpen)
      await harness.press(.typing("Д", on: "l"), [.command, .shift])
      #expect(!harness.list.isLabelMenuOpen)
      await harness.press(.typing("а", on: "f"), .command)
      #expect(harness.list.focus == .search)
    }
  }

  @Test func theFirstLetterTypedFromTheListIsTypedByTheField() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one"])
      try await harness.show()
      await harness.press(.up)
      #expect(harness.list.focus == .list)
      await harness.type("hi")
      #expect(harness.input.text == "hi")
      #expect(harness.list.focus == .input)
      harness.endEventUndoGroup()
      await harness.press(.character("z"), .command)
      #expect(harness.input.text == "", "the first letter was not typed in the field")
    }
  }

  @Test func theFirstLetterTypedFromTheListIsTypedByTheSearchWhileSearching() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["staging", "station"])
      try await harness.show()
      harness.list.query = "sta"
      await harness.settle()
      harness.list.perform(.move(1))
      await harness.settle()
      #expect(harness.list.focus == .list)
      await harness.type("gi")
      #expect(harness.list.query == "stagi")
      #expect(harness.list.focus == .search)
      harness.endEventUndoGroup()
      await harness.press(.character("z"), .command)
      #expect(harness.list.query == "sta", "the first letter was not typed in the search")
    }
  }

  @Test func anAccentKeyPressedInTheListStartsTypingInTheField() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one"])
      try await harness.show()
      await harness.press(.up)
      await harness.press(.typing("", on: "e"), .option)
      #expect(harness.list.focus == .input)
      #expect(harness.panel.firstResponder === harness.inputField?.currentEditor())
    }
  }
}

import AppKit
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct InputFocusTests {
  struct Rig {
    let fixture: ListFixture
    let panel: ThoughtsPanel
    let hosting: NSHostingView<PanelRootView>
    let field: InputTextField
  }

  static func rig() throws -> Rig {
    let fixture = try ListFixture()
    let defaults = try Throwaway.defaults()
    let hosting = NSHostingView(
      rootView: PanelRootView(
        preferences: Preferences(defaults: defaults), list: fixture.model, input: fixture.input))
    hosting.sizingOptions = []
    let panel = ThoughtsPanel(content: hosting)
    panel.setContentSize(NSSize(width: PanelController.width, height: PanelController.maxHeight))
    hosting.layoutSubtreeIfNeeded()
    let field = try #require(PasteFieldTests.inputFields(in: hosting).first)
    return Rig(fixture: fixture, panel: panel, hosting: hosting, field: field)
  }

  static func pump() {
    RunLoop.main.run(mode: .default, before: Date())
  }

  static func settle() async {
    try? await Task.sleep(for: .milliseconds(400))
  }

  @Test func leavingSearchWithEscapeReturnsTypingToTheInput() async throws {
    let rig = try Self.rig()
    #expect(rig.panel.makeFirstResponder(rig.field))
    rig.fixture.model.perform(.focusSearch)
    await Self.settle()
    #expect(rig.field.currentEditor() == nil)
    #expect(rig.panel.firstResponder is NSTextView)
    rig.fixture.model.query = "staging"
    rig.fixture.model.perform(.clearSearch)
    await Self.settle()
    #expect(rig.fixture.model.focus == .input)
    let editor = try #require(rig.field.currentEditor())
    #expect(rig.panel.firstResponder === editor)
    rig.panel.makeFirstResponder(nil)
  }

  @Test func theInputTakesFocusBackAfterTheListHadIt() async throws {
    let rig = try Self.rig()
    #expect(rig.panel.makeFirstResponder(rig.field))
    rig.fixture.model.focus = .list
    await Self.settle()
    rig.fixture.model.perform(.backToInput)
    await Self.settle()
    let editor = try #require(rig.field.currentEditor())
    #expect(rig.panel.firstResponder === editor)
    rig.panel.makeFirstResponder(nil)
  }

  @Test func textFieldsOfThePanelDoNotRegisterForDrags() async throws {
    let rig = try Self.rig()
    #expect(rig.panel.makeFirstResponder(rig.field))
    let input = try #require(rig.panel.firstResponder as? NSTextView)
    #expect(input.registeredDraggedTypes.isEmpty)
    rig.fixture.model.perform(.focusSearch)
    await Self.settle()
    let search = try #require(rig.panel.firstResponder as? NSTextView)
    #expect(search === input)
    #expect(search.undoManager === rig.panel.sharedUndoManager)
    #expect(search.registeredDraggedTypes.isEmpty)
    let edit = EditTextView()
    #expect(edit.registeredDraggedTypes.isEmpty)
    rig.panel.makeFirstResponder(nil)
  }

  @Test func typingFromTheListAppendsToTheInputAtTheCaret() async throws {
    try await PanelHarness.run { harness in
      try harness.seed(["one"])
      try await harness.show()
      harness.input.text = "ab"
      harness.list.perform(.selectNewest)
      await harness.settle()
      #expect(harness.panel.firstResponder === harness.panel)
      await harness.type("cd")
      let editor = try #require(harness.inputField?.currentEditor())
      #expect(harness.panel.firstResponder === editor)
      #expect(harness.input.text == "abcd")
      #expect(editor.string == "abcd")
      #expect(editor.selectedRange == NSRange(location: 4, length: 0))
    }
  }
}

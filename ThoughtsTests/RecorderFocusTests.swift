import AppKit
import KeyboardShortcuts
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
struct RecorderFocusTests {
  @Test func focusKeepsTheShortcutWithinTheFieldAndUnselected() throws {
    let host = NSHostingView(rootView: ShortcutRecorder(for: .summon).padding(20))
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 200, height: 70), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let recorder = try #require(Self.recorder(in: host))
    window.makeFirstResponder(recorder)
    window.update()
    RunLoop.main.run(mode: .default, before: Date())
    host.layoutSubtreeIfNeeded()
    window.update()
    let editor = try #require(recorder.currentEditor() as? NSTextView)
    let clip = try #require(editor.superview)
    #expect(editor.selectedRange().length == 0)
    #expect(clip !== recorder)
    #expect(editor.frame == CGRect(origin: .zero, size: clip.bounds.size))
    window.makeFirstResponder(nil)
  }

  @Test(arguments: zip([false, true], ["After", "Before"]))
  func tabGoesToTheNextFieldAndShiftTabToTheOneBefore(shifted: Bool, neighbor: String) throws {
    let window = try Self.windowAfterTabInTheShortcutField(
      of: VStack {
        TextField("Before", text: .constant(""))
        ShortcutRecorder(for: .summon)
        TextField("After", text: .constant(""))
      }, shifted: shifted)
    let field = (window.firstResponder as? NSText)?.delegate as? NSTextField
    #expect(field?.placeholderString == neighbor)
    window.makeFirstResponder(nil)
  }

  @Test(arguments: [false, true])
  func tabLeavesAShortcutFieldThatIsTheOnlyField(shifted: Bool) throws {
    let window = try Self.windowAfterTabInTheShortcutField(
      of: ShortcutRecorder(for: .summon), shifted: shifted)
    #expect(window.firstResponder === window)
    window.makeFirstResponder(nil)
  }

  private static func windowAfterTabInTheShortcutField(
    of page: some View, shifted: Bool
  ) throws -> NSWindow {
    let host = NSHostingView(rootView: page.padding(20))
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 200, height: 140), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let recorder = try #require(Self.recorder(in: host))
    window.makeFirstResponder(recorder)
    #expect(window.firstResponder === recorder.currentEditor())
    let tab = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: shifted ? .shift : [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
        context: nil, characters: shifted ? "\u{19}" : "\t",
        charactersIgnoringModifiers: shifted ? "\u{19}" : "\t", isARepeat: false, keyCode: 48))
    NSApp.sendEvent(tab)
    return window
  }

  private static func recorder(in view: NSView) -> KeyboardShortcuts.RecorderCocoa? {
    if let match = view as? KeyboardShortcuts.RecorderCocoa { return match }
    return view.subviews.lazy.compactMap { recorder(in: $0) }.first
  }
}

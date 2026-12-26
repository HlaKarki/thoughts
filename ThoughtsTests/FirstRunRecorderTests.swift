import AppKit
import KeyboardShortcuts
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway, .serialized)
struct FirstRunRecorderTests {
  @Test func bothShortcutFieldsHaveASpokenName() throws {
    let model = try SettingsFixtures.firstRun(
      system: FakeSystem(), preferences: SettingsFixtures.preferences())
    func names() -> [String] {
      VoiceOver.names(
        shownBy: VoiceOver.host(FirstRunView(model: model), width: FirstRunView.size.width))
    }
    #expect(model.step == .summonKey)
    #expect(names().contains("Summon key"))
    model.advance()
    #expect(model.step == .gesture)
    #expect(names().contains("Shortcut"))
  }

  @Test func pressingKeysInTheShortcutFieldRecordsTheCaptureShortcut() async throws {
    let stored = KeyboardShortcuts.getShortcut(for: .capture)
    KeyboardShortcuts.setShortcut(nil, for: .capture)
    defer { KeyboardShortcuts.setShortcut(stored, for: .capture) }
    let preferences = try SettingsFixtures.preferences()
    let model = try SettingsFixtures.firstRun(system: FakeSystem(), preferences: preferences)
    model.advance()
    #expect(model.step == .gesture)
    let window = NSWindow(
      contentRect: CGRect(origin: .zero, size: FirstRunView.size),
      styleMask: FirstRunWindowController.styleMask, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: FirstRunView(model: model))
    host.sizingOptions = []
    window.contentView = host
    window.setFrameOrigin(PanelHarness.offscreenFrame().origin)
    window.orderFrontRegardless()
    try KeyWindowSeam.install(window)
    defer {
      KeyWindowSeam.remove()
      window.orderOut(nil)
    }
    let shown = await Self.wait { Self.recorder(in: host)?.window != nil }
    #expect(shown, "step 2 never drew its shortcut field")
    let recorder = try #require(Self.recorder(in: host))
    window.makeFirstResponder(recorder)
    let recording = await Self.wait {
      recorder.currentEditor() != nil && window.firstResponder === recorder.currentEditor()
    }
    #expect(recording, "focusing the field never started recording")
    for kind in [NSEvent.EventType.keyDown, .keyUp] {
      let event = try #require(
        NSEvent.keyEvent(
          with: kind, location: .zero, modifierFlags: [.control, .option],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false,
          keyCode: 40))
      NSApp.postEvent(event, atStart: false)
    }
    _ = await Self.wait { KeyboardShortcuts.getShortcut(for: .capture) != nil }
    #expect(KeyboardShortcuts.getShortcut(for: .capture)?.description == "⌃⌥K")
    #expect(preferences.captureMethod == .shortcut)
  }

  private static func wait(_ done: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(10)
    while !done() {
      guard ContinuousClock.now < deadline else { return false }
      try? await Task.sleep(for: .milliseconds(10))
    }
    return true
  }

  private static func recorder(in view: NSView) -> KeyboardShortcuts.RecorderCocoa? {
    if let match = view as? KeyboardShortcuts.RecorderCocoa { return match }
    return view.subviews.lazy.compactMap { recorder(in: $0) }.first
  }
}

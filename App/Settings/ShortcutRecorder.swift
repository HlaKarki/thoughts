import AppKit
import KeyboardShortcuts
import SwiftUI

struct ShortcutRecorder: NSViewRepresentable {
  let name: KeyboardShortcuts.Name
  var onChange: ((KeyboardShortcuts.Shortcut?) -> Void)?

  init(for name: KeyboardShortcuts.Name, onChange: ((KeyboardShortcuts.Shortcut?) -> Void)? = nil) {
    self.name = name
    self.onChange = onChange
  }

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  func makeNSView(context: Context) -> KeyboardShortcuts.RecorderCocoa {
    let recorder = KeyboardShortcuts.RecorderCocoa(for: name) { shortcut in
      context.coordinator.onChange?(shortcut)
    }
    recorder.setContentHuggingPriority(.defaultLow, for: .horizontal)
    context.coordinator.watch(recorder)
    return recorder
  }

  func updateNSView(_ recorder: KeyboardShortcuts.RecorderCocoa, context: Context) {
    context.coordinator.onChange = onChange
    recorder.shortcutName = name
  }

  static func tabOut(with event: NSEvent) -> Bool {
    guard event.type == .keyDown, let window = event.window,
      let editor = window.firstResponder as? NSText,
      let recorder = editor.delegate as? KeyboardShortcuts.RecorderCocoa
    else { return false }
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    switch (event.specialKey, modifiers) {
    case (.tab, []): window.selectKeyView(following: recorder)
    case (.backTab, .shift): window.selectKeyView(preceding: recorder)
    default: return false
    }
    let isOnlyStop = (window.firstResponder as? NSText)?.delegate === recorder
    if isOnlyStop { window.makeFirstResponder(nil) }
    return true
  }

  static func refuseInitialFocus(in window: NSWindow) {
    var views = [window.contentView].compactMap { $0 }
    while let view = views.popLast() {
      (view as? KeyboardShortcuts.RecorderCocoa)?.viewDidMoveToWindow()
      views += view.subviews
    }
  }

  @MainActor
  final class Coordinator {
    var onChange: ((KeyboardShortcuts.Shortcut?) -> Void)?
    private var observer: NSObjectProtocol?
    private weak var recorder: KeyboardShortcuts.RecorderCocoa?

    func watch(_ recorder: KeyboardShortcuts.RecorderCocoa) {
      self.recorder = recorder
      observer = NotificationCenter.default.addObserver(
        forName: NSWindow.didUpdateNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.settleEditor() }
      }
    }

    private func settleEditor() {
      guard let recorder, let editor = recorder.currentEditor() as? NSTextView,
        let clip = editor.superview, clip !== recorder
      else { return }
      recorder.layoutSubtreeIfNeeded()
      let fitted = CGRect(origin: .zero, size: clip.bounds.size)
      if editor.frame != fitted { editor.frame = fitted }
      if editor.selectedRange().length > 0 {
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
      }
    }

    isolated deinit {
      if let observer { NotificationCenter.default.removeObserver(observer) }
    }
  }
}

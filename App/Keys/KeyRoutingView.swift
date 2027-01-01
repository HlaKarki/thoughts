import AppKit
import SwiftUI

extension NSEvent {
  var shortcutLetter: String? {
    let latin = modifierFlags.contains(.command) ? characters(byApplyingModifiers: .command) : nil
    return (latin ?? charactersIgnoringModifiers)?.lowercased()
  }

  var typedCharacters: String {
    guard let characters, !characters.isEmpty else {
      return self.characters(byApplyingModifiers: modifierFlags) ?? ""
    }
    return characters
  }
}

extension KeyStroke {
  init?(event: NSEvent) {
    guard event.type == .keyDown else { return nil }
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    var modifiers: EventModifiers = []
    if flags.contains(.command) { modifiers.insert(.command) }
    if flags.contains(.shift) { modifiers.insert(.shift) }
    if flags.contains(.option) { modifiers.insert(.option) }
    if flags.contains(.control) { modifiers.insert(.control) }
    let key: KeyEquivalent
    switch event.keyCode {
    case 126: key = .upArrow
    case 125: key = .downArrow
    case 36, 76: key = .return
    case 53: key = .escape
    case 48: key = .tab
    case 49: key = .space
    case 51: key = .delete
    default:
      guard let character = event.shortcutLetter?.first ?? event.typedCharacters.first else {
        return nil
      }
      key = KeyEquivalent(character)
    }
    self.init(key: key, modifiers: modifiers, characters: event.typedCharacters)
  }
}

enum KeyHandling {
  case ignored
  case handled
  case typed(in: FocusableTextField.Type)
}

struct KeyRoutingView: NSViewRepresentable {
  let handle: (KeyStroke) -> KeyHandling

  func makeNSView(context: Context) -> MonitorView {
    MonitorView()
  }

  func updateNSView(_ view: MonitorView, context: Context) {
    view.handle = handle
  }

  final class MonitorView: NSView {
    var handle: ((KeyStroke) -> KeyHandling)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let monitor { NSEvent.removeMonitor(monitor) }
      monitor = nil
      guard window != nil else { return }
      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        let consumed = MainActor.assumeIsolated { self?.consumes(event) ?? false }
        return consumed ? nil : event
      }
    }

    private func consumes(_ event: NSEvent) -> Bool {
      guard event.window === window, let stroke = KeyStroke(event: event) else { return false }
      if let editor = window?.firstResponder as? NSTextView, editor.hasMarkedText() {
        return false
      }
      switch handle?(stroke) {
      case .handled: return true
      case .typed(let field):
        FocusableTextField.first(field, in: window)?.setFocused(true)
        return false
      case .ignored, nil: return false
      }
    }
  }
}

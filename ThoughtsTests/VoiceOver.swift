import AppKit
import SwiftUI

@MainActor
enum VoiceOver {
  struct Element: Equatable {
    let name: String
    var value: String?
  }

  static func elements(in view: some View, width: CGFloat = 476) -> [Element] {
    let assistive = "accessibilityEnhancedUserInterface"
    let before = NSApp.value(forKey: assistive)
    NSApp.setValue(true, forKey: assistive)
    defer { NSApp.setValue(before, forKey: assistive) }
    let hosting = NSHostingView(rootView: view.frame(width: width))
    hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
    hosting.layoutSubtreeIfNeeded()
    return leaves(under: hosting)
  }

  static func names(in view: some View, width: CGFloat = 476) -> [String] {
    elements(in: view, width: width).map(\.name)
  }

  private static func leaves(under parent: NSObject) -> [Element] {
    children(of: parent).flatMap { child in
      let nested = leaves(under: child)
      return nested.isEmpty ? [element(for: child)].compactMap(\.self) : nested
    }
  }

  private static func element(for object: NSObject) -> Element? {
    let value = text(object, "accessibilityValue")
    let name = text(object, "accessibilityLabel") ?? text(object, "accessibilityTitle")
    if let name, !name.isEmpty { return Element(name: name, value: value) }
    return value.map { Element(name: $0) }
  }

  private static func children(of object: NSObject) -> [NSObject] {
    answer(object, "accessibilityChildren") as? [NSObject] ?? []
  }

  private static func text(_ object: NSObject, _ question: String) -> String? {
    switch answer(object, question) {
    case let text as NSAttributedString: text.string
    case let text as String: text
    case let number as NSNumber: number.stringValue
    default: nil
    }
  }

  private static func answer(_ object: NSObject, _ question: String) -> Any? {
    let selector = NSSelectorFromString(question)
    guard object.responds(to: selector) else { return nil }
    return object.perform(selector)?.takeUnretainedValue()
  }
}

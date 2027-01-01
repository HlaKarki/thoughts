import AppKit
import SwiftUI
import Testing

@MainActor
enum VoiceOver {
  struct Element: Equatable {
    let name: String
    var value: String?
  }

  static func host(_ view: some View, width: CGFloat = 476) -> NSView {
    let hosting = NSHostingView(rootView: view.frame(width: width))
    hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
    return hosting
  }

  static func elements(shownBy hosting: NSView) -> [Element] {
    reading(hosting) { leaves(under: hosting).map(\.element) }
  }

  static func names(shownBy hosting: NSView) -> [String] {
    elements(shownBy: hosting).map(\.name)
  }

  static func elements(in view: some View, width: CGFloat = 476) -> [Element] {
    elements(shownBy: host(view, width: width))
  }

  static func names(in view: some View, width: CGFloat = 476) -> [String] {
    elements(in: view, width: width).map(\.name)
  }

  static func headings(shownBy hosting: NSView) -> [String] {
    reading(hosting) {
      leaves(under: hosting).filter { text($0.object, "accessibilityRole") == "AXHeading" }
        .map(\.element.name)
    }
  }

  static func press(_ name: String, shownBy hosting: NSView) {
    press(name, shownBy: hosting) { $0.name == name }
  }

  static func press(_ element: Element, shownBy hosting: NSView) {
    press(element.name, shownBy: hosting) { $0 == element }
  }

  static func press(_ name: String, inside container: String, shownBy hosting: NSView) {
    press(name, shownBy: hosting, inside: container) { $0.name == name }
  }

  private static func press(
    _ name: String, shownBy hosting: NSView, inside container: String? = nil,
    where matches: (Element) -> Bool
  ) {
    reading(hosting) {
      let root: NSObject? = container.map { find($0, under: hosting) } ?? hosting
      guard let root, let target = leaves(under: root).first(where: { matches($0.element) })?.object
      else {
        Issue.record("VoiceOver finds nothing named \(name) to press")
        return
      }
      _ = target.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
    }
  }

  private static func reading<Answer>(_ hosting: NSView, _ read: () -> Answer) -> Answer {
    let assistive = "accessibilityEnhancedUserInterface"
    let before = NSApp.value(forKey: assistive)
    NSApp.setValue(true, forKey: assistive)
    defer { NSApp.setValue(before, forKey: assistive) }
    hosting.layoutSubtreeIfNeeded()
    return read()
  }

  private static func find(_ name: String, under parent: NSObject) -> NSObject? {
    for child in children(of: parent) {
      if text(child, "accessibilityLabel") == name { return child }
      if let found = find(name, under: child) { return found }
    }
    return nil
  }

  private static func leaves(under parent: NSObject) -> [(object: NSObject, element: Element)] {
    children(of: parent).flatMap { child in
      let nested = leaves(under: child)
      guard nested.isEmpty else { return nested }
      return element(for: child).map { [(child, $0)] } ?? []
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

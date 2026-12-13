import AppKit

enum LabelAnnouncement {
  static func opened(count: Int) -> String {
    count == 1
      ? String(localized: "1 label matches") : String(localized: "\(count) labels match")
  }

  static func highlighted(name: String, count: Int) -> String {
    count == 1
      ? String(localized: "\(name), 1 thought") : String(localized: "\(name), \(count) thoughts")
  }

  static func highlighted(name: String, count: Int, isChecked: Bool) -> String {
    guard isChecked else { return highlighted(name: name, count: count) }
    return "\(name), \(String(localized: "Checked")), \(Self.count(count))"
  }

  static func count(_ count: Int) -> String {
    count == 1 ? String(localized: "1 thought") : String(localized: "\(count) thoughts")
  }

  static func makeRow(name: String) -> String {
    String(localized: "Make label \u{201C}\(name)\u{201D}")
  }

  static func post(_ text: String) {
    NSAccessibility.post(
      element: NSApp as Any, notification: .announcementRequested,
      userInfo: [
        .announcement: text,
        .priority: NSAccessibilityPriorityLevel.high.rawValue,
      ])
  }
}

import AppKit
import SwiftUI
import ThoughtsCore

struct Palette {
  let scheme: ColorScheme

  var isDark: Bool { scheme == .dark }
  var settingsWindow: Color { isDark ? Color(white: 0.118) : Color(white: 0.949) }
  var group: Color { isDark ? Color(white: 0.165) : .white }
  var divider: Color { isDark ? Color(white: 0.2) : Color(white: 0.933) }
  var selection: Color { isDark ? Color(white: 0.212) : Color(white: 0.929) }
}

extension Modifier {
  var twiceTitle: LocalizedStringKey {
    switch self {
    case .shift: "Press Shift twice"
    case .option: "Press Option twice"
    case .control: "Press Control twice"
    case .command: "Press Command twice"
    }
  }
}

extension Modifier {
  var symbolName: String {
    switch self {
    case .shift: "shift"
    case .option: "option"
    case .control: "control"
    case .command: "command"
    }
  }
}

extension NSColor {
  static func helpGray(for appearance: NSAppearance.Name?) -> NSColor {
    let (white, alpha): (CGFloat, CGFloat) =
      switch appearance {
      case .darkAqua: (1, 0.55)
      case .accessibilityHighContrastAqua: (0.302, 1)
      case .accessibilityHighContrastDarkAqua: (1, 0.75)
      default: (0.431, 1)
      }
    return NSColor(srgbRed: white, green: white, blue: white, alpha: alpha)
  }
}

extension Color {
  static let helpGray = Color(
    nsColor: NSColor(name: nil) { appearance in
      .helpGray(
        for: appearance.bestMatch(from: [
          .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
        ]))
    })
}

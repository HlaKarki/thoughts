import AppKit
import SwiftUI

struct ClipboardAccessRow: View {
  let model: SettingsModel

  private var note: String {
    model.clipboardAccess == .alwaysDeny
      ? String(localized: "Offers show no preview.")
      : String(localized: "Needed for image previews.")
  }

  private var status: String {
    switch model.clipboardAccess {
    case .alwaysAllow: String(localized: "Allowed")
    case .alwaysDeny: String(localized: "Blocked")
    default: String(localized: "Asks permission")
    }
  }

  var body: some View {
    SettingsRow(title: "Paste from other apps", note: .help(note)) {
      RowStatusText(status: .plain(status))
      if model.clipboardAccess != .alwaysAllow {
        Button("Open Privacy & Security") { model.openClipboardSettings() }
      }
    }
  }
}

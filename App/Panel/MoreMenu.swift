import AppKit
import SwiftUI

struct MoreMenu: View {
  @Bindable var preferences: Preferences
  let shared: SharedMenuItems
  var onClearDone: (() -> Void)?
  var onNewLabel: (() -> Void)?

  private var updateAvailable: Bool { shared.isUpdateWaiting }

  static let dotSize: CGFloat = 6
  private static let repository = URL(string: "https://github.com/HlaKarki/thoughts")!

  static func shortcut(for item: SharedMenuItem) -> KeyboardShortcut? {
    guard let key = item.key,
      ThoughtsPanel.standardKey(key.keyEquivalent, key.modifiers) != .belongsToFrontApp
    else { return nil }
    return key.shortcut
  }

  var body: some View {
    Menu {
      if let update = shared.updateAvailable {
        SharedMenuButton(item: update)
        Divider()
      }
      Toggle("Keep open", isOn: $preferences.keepOpen)
      Button("New label…") { onNewLabel?() }
        .disabled(onNewLabel == nil)
      Button("Clear done") { onClearDone?() }
        .disabled(onClearDone == nil)
      Divider()
      SharedMenuButton(item: shared.settings)
      SharedMenuButton(item: shared.openFolder)
      SharedMenuButton(item: shared.checkForUpdates)
      Link("Star on GitHub", destination: Self.repository)
      Divider()
      SharedMenuButton(item: shared.quit)
    } label: {
      Image(systemName: "ellipsis")
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(Color(nsColor: .systemGray))
        .frame(width: 32, height: 32)
        .overlay(alignment: .topTrailing) {
          if updateAvailable {
            Circle()
              .fill(Color(nsColor: .controlAccentColor))
              .frame(width: Self.dotSize, height: Self.dotSize)
              .padding(6)
          }
        }
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
  }
}

private struct SharedMenuButton: View {
  let item: SharedMenuItem

  var body: some View {
    Button(item.title) { item.perform() }
      .keyboardShortcut(MoreMenu.shortcut(for: item))
      .disabled(!item.isEnabled)
  }
}

import SwiftUI

enum RowHeight {
  static let window: CGFloat = 44
  static let sheet: CGFloat = 38
  static let twoLines: CGFloat = 56
}

enum RowNote: Equatable {
  case help(String)
  case warning(String)
}

enum RowStatus: Equatable {
  case plain(String)
  case warning(String)
}

struct SettingsRow<Trailing: View>: View {
  let title: LocalizedStringKey
  var note: RowNote?
  var keepsTwoLines = false
  var base = RowHeight.window
  @ViewBuilder let trailing: Trailing

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 3) {
        Text(title)
          .font(.system(size: 13))
          .foregroundStyle(Color(nsColor: .labelColor))
        if let note { RowNoteLine(note: note) }
      }
      .fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, 7)
      .dimmedWhenDisabled()
      .accessibilityElement(children: .combine)
      Spacer(minLength: 8)
      HStack(spacing: 8) { trailing }
    }
    .padding(.horizontal, 12)
    .frame(minHeight: note != nil || keepsTwoLines ? RowHeight.twoLines : base)
  }
}

private struct RowNoteLine: View {
  let note: RowNote

  var body: some View {
    Group {
      switch note {
      case .help(let text): Text(verbatim: text).foregroundStyle(Color.helpGray)
      case .warning(let text): WarningText(text: text)
      }
    }
    .font(.system(size: 12))
  }
}

struct RowStatusText: View {
  let status: RowStatus

  var body: some View {
    Group {
      switch status {
      case .plain(let text): Text(verbatim: text).foregroundStyle(Color.helpGray)
      case .warning(let text): WarningText(text: text)
      }
    }
    .font(.system(size: 13))
    .fixedSize()
    .dimmedWhenDisabled()
  }
}

extension View {
  func dimmedWhenDisabled() -> some View { modifier(DimmedWhenDisabled()) }
}

private struct DimmedWhenDisabled: ViewModifier {
  @Environment(\.isEnabled) private var isEnabled

  func body(content: Content) -> some View { content.opacity(isEnabled ? 1 : 0.5) }
}

private struct WarningText: View {
  let text: String

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(Color(nsColor: .systemOrange))
        .accessibilityHidden(true)
      Text(verbatim: text)
        .foregroundStyle(Color(nsColor: .labelColor))
        .lineLimit(nil)
    }
  }
}

struct SettingsSwitch: View {
  let title: LocalizedStringKey
  @Binding var isOn: Bool

  var body: some View {
    Toggle(title, isOn: $isOn)
      .labelsHidden()
      .toggleStyle(.switch)
      .controlSize(.small)
  }
}

struct RowDivider: View {
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    Rectangle()
      .fill(Palette(scheme: colorScheme).divider)
      .frame(height: 1)
      .padding(.horizontal, 12)
  }
}

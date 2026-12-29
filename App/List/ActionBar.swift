import AppKit
import SwiftUI

struct ActionBar: View {
  let focus: Focus
  let hasEntries: Bool
  let inputIsEmpty: Bool
  let hasAttachment: Bool
  var isPreviewing = false
  var feedback: Feedback?
  var suggestion = false
  var hashtagInSearch = false
  var labelSelected = false

  var body: some View {
    ZStack(alignment: .trailing) {
      ViewThatFits(in: .horizontal) {
        ForEach(Array(hintSets.enumerated()), id: \.offset) { _, hints in
          row(hints)
        }
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
      .opacity(feedback == nil ? 1 : 0)
      .accessibilityHidden(feedback != nil)
      if let feedback {
        FeedbackLine(feedback: feedback)
          .frame(maxWidth: .infinity, alignment: .trailing)
          .transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 16)
    .animation(.easeOut(duration: 0.15), value: feedback?.id)
    .onChange(of: feedback?.id) {
      guard let text = feedback?.text else { return }
      NSAccessibility.post(
        element: NSApp as Any, notification: .announcementRequested,
        userInfo: [
          .announcement: text,
          .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
  }

  private func row(_ hints: [Hint]) -> some View {
    HStack(spacing: 14) {
      ForEach(hints, id: \.key) { hint in
        KeyHint(label: hint.label, key: hint.key)
      }
    }
    .padding(.horizontal, 4)
  }

  private var hintSets: [[Hint]] {
    let base = hints
    guard focus == .list else { return [base] }
    let exit = isPreviewing ? Hint(label: "Close", key: "space") : Hint(label: "Back", key: "esc")
    return [base + [exit], base]
  }

  private var hints: [Hint] {
    switch focus {
    case .list:
      return [
        Hint(label: "Copy", key: "⌘C"),
        Hint(label: "Edit", key: "↵"),
        Hint(label: "Done", key: "⌘↵"),
        Hint(label: "Actions", key: "⌘K"),
      ]
    case .menu:
      return [Hint(label: "Run", key: "↵"), Hint(label: "Close", key: "esc")]
    case .picker:
      return [
        Hint(label: "Pick", key: "↵"), Hint(label: "Pick more", key: "⌘↵"),
        Hint(label: "Close", key: "esc"),
      ]
    case .labelMenu:
      return [
        Hint(label: "Pick", key: "↵"), Hint(label: "Move", key: "↑↓"),
        Hint(label: "Close", key: "esc"),
      ]
    case .name:
      return [Hint(label: "Save", key: "↵"), Hint(label: "Cancel", key: "esc")]
    case .edit:
      return [
        Hint(label: "Save", key: "↵"),
        Hint(label: "New line", key: "⇧↵"),
        Hint(label: "Cancel", key: "esc"),
      ]
    case .search:
      if hashtagInSearch {
        return [
          Hint(label: "Pick", key: "⇥"), Hint(label: "Results", key: "↵"),
          Hint(label: "Clear", key: "esc"),
        ]
      }
      return [Hint(label: "Select", key: "↓"), Hint(label: "Clear", key: "esc")]
    case .input:
      if suggestion {
        return [
          Hint(label: "Pick", key: "⇥"), Hint(label: "Move", key: "↑↓"),
          Hint(label: "Save as typed", key: "↵"),
        ]
      }
      if hasAttachment {
        return [
          Hint(label: "Add", key: "↵"), Hint(label: "Label", key: "⌘L"),
          Hint(label: "Remove image", key: "esc"),
        ]
      }
      var hints: [Hint] = []
      if inputIsEmpty {
        if hasEntries { hints.append(Hint(label: "Select", key: "↑")) }
      } else {
        hints.append(Hint(label: "Add", key: "↵"))
      }
      hints.append(Hint(label: "Label", key: "⌘L"))
      if hasEntries { hints.append(Hint(label: "Search", key: "⌘F")) }
      hints.append(Hint(label: escapeLabel, key: "esc"))
      return hints
    }
  }

  private var escapeLabel: LocalizedStringKey {
    if hashtagInSearch { return "Clear" }
    return labelSelected ? "All" : "Hide"
  }

  private struct Hint {
    let label: LocalizedStringKey
    let key: String
  }
}

struct KeyHint: View {
  let label: LocalizedStringKey
  let key: String

  var body: some View {
    HStack(spacing: 5) {
      Text(label)
      Text(verbatim: key)
        .padding(.horizontal, 4)
        .frame(minWidth: 16, minHeight: 16)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
    }
    .font(.system(size: 11))
    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
    .frame(height: 16)
  }
}

struct FeedbackLine: View {
  let feedback: Feedback

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: symbol)
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(tint)
      Text(verbatim: feedback.text)
        .lineLimit(1)
        .truncationMode(.middle)
    }
    .font(.system(size: 11))
    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
    .padding(.horizontal, 4)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(feedback.text)
  }

  private var symbol: String {
    feedback.kind == .confirmation ? "checkmark" : "exclamationmark.triangle"
  }

  private var tint: Color {
    feedback.kind == .confirmation
      ? Color(nsColor: .secondaryLabelColor) : Color(nsColor: .systemOrange)
  }
}

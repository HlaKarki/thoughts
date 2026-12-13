import SwiftUI
import ThoughtsCore

struct RowFrame<Content: View>: View {
  let time: String
  let selected: Bool
  var hovered = false
  @ViewBuilder let content: Content
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      content
        .frame(maxWidth: .infinity, alignment: .leading)
      Text(verbatim: time)
        .font(.system(size: 11))
        .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .frame(minWidth: 40, minHeight: 18, alignment: .trailing)
    }
    .padding(.vertical, 8)
    .padding(.horizontal, 6)
    .background {
      if selected || hovered {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(Color.primary.opacity(fillOpacity))
      }
    }
    .contentShape(Rectangle())
  }

  private var fillOpacity: Double {
    switch (selected, colorScheme == .dark) {
    case (true, true): 0.12
    case (true, false): 0.08
    case (false, true): 0.06
    case (false, false): 0.04
    }
  }
}

struct ThoughtRow: View {
  let thought: Thought
  let time: String
  let selected: Bool
  var hovered = false
  var terms: [String]?
  var imageExcerpt: String?
  var hiddenLabels: Set<String> = []

  private static let doneOpacity = 0.45
  private static let doneTextOpacity = 0.7

  var body: some View {
    RowFrame(time: time, selected: selected, hovered: hovered) {
      VStack(alignment: .leading, spacing: 2) {
        switch thought.content {
        case .text(let text):
          label(of: text)
        case .image(let fileName, let note):
          VStack(alignment: .leading, spacing: 6) {
            RowThumbnail(
              url: thought.file.deletingLastPathComponent().appendingPathComponent(fileName)
            )
            .opacity(isDone ? Self.doneOpacity : 1)
            if !note.isEmpty { label(of: note) }
          }
        }
        if !shownTags.isEmpty { TagLine(tags: shownTags, selected: selected) }
        if let terms { SourceLine(thought: thought, terms: terms) }
        if let terms, let imageExcerpt { ImageTextLine(excerpt: imageExcerpt, terms: terms) }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: spokenLabel))
  }

  private var shownTags: [String] {
    thought.tags.filter { !hiddenLabels.contains(LabelRules.key($0)) }
  }

  private var isDone: Bool { thought.done != nil }

  private func label(of text: String) -> some View {
    Text(SearchHighlight.attributed(text, terms: terms ?? []))
      .font(.system(size: 13))
      .lineSpacing(2)
      .padding(.vertical, 1)
      .lineLimit(4)
      .truncationMode(.tail)
      .strikethrough(isDone)
      .foregroundStyle(
        isDone
          ? Color(nsColor: .secondaryLabelColor).opacity(Self.doneTextOpacity)
          : Color(nsColor: .labelColor)
      )
      .fixedSize(horizontal: false, vertical: true)
  }

  var spokenLabel: String {
    var parts: [String]
    switch thought.content {
    case .text(let text):
      parts = [text]
    case .image(_, let note):
      parts = [String(localized: "Screenshot")]
      if !note.isEmpty { parts.append(note) }
    }
    parts.append(time)
    if thought.cleared { parts.append(String(localized: "Cleared")) }
    if isDone { parts.append(String(localized: "done")) }
    if !shownTags.isEmpty {
      parts.append(String(localized: "Labels: \(shownTags.joined(separator: ", "))"))
    }
    return parts.joined(separator: ", ")
  }
}

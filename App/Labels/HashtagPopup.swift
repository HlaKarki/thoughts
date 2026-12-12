import SwiftUI

struct HashtagPopup: View {
  let names: [String]
  let counts: [Int]
  let make: String?
  let highlight: Int
  let onPick: (Int) -> Void

  static let width = PopupMetrics.width
  static let rowHeight = PopupMetrics.rowHeight
  static let leading = PopupMetrics.leading
  static let bottom = PopupMetrics.bottom

  private var rowCount: Int { names.count + (make == nil ? 0 : 1) }

  var body: some View {
    PopupRows(rowCount: rowCount, highlight: highlight) {
      ForEach(Array(names.enumerated()), id: \.offset) { offset, name in
        row(highlighted: offset == highlight, offset: offset) {
          Text(verbatim: name)
            .font(.system(size: 13))
            .foregroundStyle(Color(nsColor: .labelColor))
            .lineLimit(1)
          Spacer(minLength: 8)
          Text(verbatim: "\(counts[offset])")
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        }
        .id(offset)
      }
      if let make {
        row(highlighted: highlight == names.count, offset: names.count) {
          Text("Make label \u{201C}\(make)\u{201D}")
            .font(.system(size: 13))
            .foregroundStyle(Color(nsColor: .labelColor))
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        .id(names.count)
      }
    }
    .padding(6)
    .popupCard()
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Label suggestions")
    .onAppear {
      LabelAnnouncement.post(LabelAnnouncement.opened(count: names.count))
    }
    .onChange(of: highlight) { _, next in
      if let text = announcement(at: next) { LabelAnnouncement.post(text) }
    }
  }

  private func announcement(at offset: Int) -> String? {
    if names.indices.contains(offset) {
      return LabelAnnouncement.highlighted(name: names[offset], count: counts[offset])
    }
    if offset == names.count, let make { return LabelAnnouncement.makeRow(name: make) }
    return nil
  }

  private func row<Content: View>(
    highlighted: Bool, offset: Int, @ViewBuilder content: () -> Content
  ) -> some View {
    Button {
      onPick(offset)
    } label: {
      HStack(spacing: 8) { content() }
        .padding(.horizontal, 8)
        .frame(height: Self.rowHeight)
        .background {
          if highlighted {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
              .fill(Color.primary.opacity(0.08))
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(highlighted ? .isSelected : [])
  }
}

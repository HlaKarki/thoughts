import AppKit
import SwiftUI
import ThoughtsCore

enum TagLineLayout {
  static let gap: CGFloat = 4
  static let padding: CGFloat = 5
  static let height: CGFloat = 16
  static let cap: CGFloat = 120

  static func shownCount(
    widths: [CGFloat], available: CGFloat, gap: CGFloat, plusWidth: (Int) -> CGFloat
  ) -> Int {
    func used(_ count: Int) -> CGFloat {
      widths.prefix(count).reduce(0, +) + CGFloat(max(count - 1, 0)) * gap
    }
    if used(widths.count) <= available { return widths.count }
    for count in stride(from: widths.count - 1, through: 0, by: -1) {
      let lead = count == 0 ? 0 : used(count) + gap
      if lead + plusWidth(widths.count - count) <= available { return count }
    }
    return 0
  }

  static func width(of name: String) -> CGFloat {
    let text = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)])
    return min(ceil(text.width) + padding * 2, cap)
  }
}

struct TagLine: View {
  let tags: [String]
  var selected = false

  var body: some View {
    GeometryReader { proxy in
      let widths = tags.map(TagLineLayout.width(of:))
      let shown = TagLineLayout.shownCount(
        widths: widths, available: proxy.size.width, gap: TagLineLayout.gap,
        plusWidth: { TagLineLayout.width(of: "+\($0)") })
      HStack(spacing: TagLineLayout.gap) {
        ForEach(Array(tags.prefix(shown).enumerated()), id: \.offset) { _, name in
          Tag(text: name, selected: selected)
        }
        if shown < tags.count { Tag(text: "+\(tags.count - shown)", selected: selected) }
      }
      .frame(width: proxy.size.width, alignment: .leading)
    }
    .frame(height: TagLineLayout.height)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

private struct Tag: View {
  let text: String
  let selected: Bool
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    Text(verbatim: text)
      .font(.system(size: 11))
      .foregroundStyle(
        colorScheme == .dark
          ? Color(nsColor: .secondaryLabelColor)
          : Color(red: 0x6E / 255, green: 0x6E / 255, blue: 0x6E / 255)
      )
      .lineLimit(1)
      .truncationMode(.tail)
      .padding(.horizontal, TagLineLayout.padding)
      .frame(height: TagLineLayout.height)
      .frame(maxWidth: TagLineLayout.cap)
      .background(
        RoundedRectangle(cornerRadius: 4, style: .continuous)
          .fill(
            colorScheme == .dark
              ? Color.white.opacity(0.08)
              : selected ? Color.white : Color(red: 0xEE / 255, green: 0xEE / 255, blue: 0xEE / 255)
          )
      )
      .fixedSize(horizontal: true, vertical: false)
  }
}

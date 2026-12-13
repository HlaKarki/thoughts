import AppKit
import SwiftUI

struct PickedLabelChip: View {
  let name: String
  let onRemove: () -> Void
  @Environment(\.colorScheme) private var colorScheme

  static let height: CGFloat = 18
  static let cap: CGFloat = 140

  var body: some View {
    HStack(spacing: 3) {
      Text(verbatim: name)
        .font(.system(size: 11))
        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        .lineLimit(1)
        .truncationMode(.tail)
      Button(action: onRemove) {
        Image(systemName: "xmark")
          .font(.system(size: 8, weight: .semibold))
          .foregroundStyle(Color(nsColor: .systemGray))
          .frame(width: 12, height: 12)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Remove label \(name)")
    }
    .padding(.leading, 6)
    .padding(.trailing, 3)
    .frame(height: Self.height)
    .frame(maxWidth: Self.cap)
    .background(fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    .accessibilityElement(children: .contain)
  }

  private var fill: Color {
    colorScheme == .dark ? Color.white.opacity(0.1) : Color(red: 0.933, green: 0.933, blue: 0.933)
  }

  static func width(of name: String) -> CGFloat {
    let text = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)])
    return min(ceil(text.width) + 6 + 3 + 3 + 12, cap)
  }
}

struct PickedLabelAdd: View {
  let onTap: () -> Void

  static let size: CGFloat = 18

  var body: some View {
    Button(action: onTap) {
      Image(systemName: "plus")
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Color(nsColor: .systemGray))
        .frame(width: Self.size, height: Self.size)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help("Label ⌘L")
    .accessibilityLabel("Add a label")
  }
}

struct TagButton: View {
  let onTap: () -> Void

  static let size: CGFloat = 24

  var body: some View {
    Button(action: onTap) {
      Image(systemName: "tag")
        .font(.system(size: 13))
        .foregroundStyle(Color(nsColor: .systemGray))
        .frame(width: Self.size, height: Self.size)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help("Label ⌘L")
    .accessibilityLabel("Add a label")
  }
}

struct PickedRowLayout {
  static let spacing: CGFloat = 4
  static let rowGap: CGFloat = 4

  static func rows(widths: [CGFloat], width: CGFloat) -> Int {
    var rows = 1
    var used: CGFloat = 0
    for item in widths {
      let next = used == 0 ? item : used + spacing + item
      if next > width, used > 0 {
        rows += 1
        used = item
      } else {
        used = next
      }
    }
    return rows
  }

  static func height(rows: Int) -> CGFloat {
    CGFloat(rows) * PickedLabelChip.height + CGFloat(max(rows - 1, 0)) * rowGap
  }
}

struct FlowLayout: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? .greatestFiniteMagnitude
    let placed = place(subviews, width: width)
    return CGSize(width: proposal.width ?? placed.maxX, height: placed.height)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let placed = place(subviews, width: bounds.width)
    for (subview, frame) in zip(subviews, placed.frames) {
      subview.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
        proposal: ProposedViewSize(frame.size))
    }
  }

  private func place(_ subviews: Subviews, width: CGFloat) -> (
    frames: [CGRect], height: CGFloat, maxX: CGFloat
  ) {
    var frames: [CGRect] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    var rowHeight: CGFloat = 0
    var maxX: CGFloat = 0
    for subview in subviews {
      let size = subview.sizeThatFits(.unspecified)
      if x > 0, x + size.width > width {
        x = 0
        y += rowHeight + PickedRowLayout.rowGap
        rowHeight = 0
      }
      frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
      x += size.width + PickedRowLayout.spacing
      rowHeight = max(rowHeight, size.height)
      maxX = max(maxX, x - PickedRowLayout.spacing)
    }
    return (frames, y + rowHeight, maxX)
  }
}

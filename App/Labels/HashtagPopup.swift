import SwiftUI

struct HashtagPopup: View {
  let names: [String]
  let counts: [Int]
  let make: String?
  let highlight: Int
  let onPick: (Int) -> Void
  @Environment(\.colorScheme) private var colorScheme

  static let width: CGFloat = 236
  static let rowHeight: CGFloat = 30
  static let leading: CGFloat = 12
  static let bottom: CGFloat = 122

  static let maxRows = 8
  static let fade: CGFloat = 12

  @State private var offset: CGFloat = 0

  private var rowCount: Int { names.count + (make == nil ? 0 : 1) }

  private var listHeight: CGFloat {
    CGFloat(min(rowCount, Self.maxRows)) * Self.rowHeight
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 0) {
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
      }
      .frame(height: listHeight)
      .onScrollGeometryChange(for: CGFloat.self) {
        $0.contentOffset.y
      } action: { _, value in
        offset = value
      }
      .mask { fadeMask }
      .onChange(of: highlight) { _, row in proxy.scrollTo(row) }
      .onAppear { proxy.scrollTo(highlight) }
    }
    .padding(6)
    .frame(width: Self.width)
    .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
    }
    .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
    .shadow(color: .black.opacity(0.16), radius: 15, y: 10)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Label suggestions")
  }

  private var fadeMask: some View {
    let top = offset > 1
    let bottom = offset + listHeight < CGFloat(rowCount) * Self.rowHeight - 1
    return VStack(spacing: 0) {
      LinearGradient(
        colors: [top ? .clear : .black, .black], startPoint: .top, endPoint: .bottom
      )
      .frame(height: Self.fade)
      Color.black
      LinearGradient(
        colors: [.black, bottom ? .clear : .black], startPoint: .top, endPoint: .bottom
      )
      .frame(height: Self.fade)
    }
  }

  private var fill: Color {
    colorScheme == .dark ? Color(white: 0.172) : Color.white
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

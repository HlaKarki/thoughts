import SwiftUI

enum PopupMetrics {
  static let width: CGFloat = 236
  static let rowHeight: CGFloat = 26
  static let leading: CGFloat = 12
  static let checkSlot: CGFloat = 14
  static let textInset: CGFloat = 8 + checkSlot + 8
  static let bottom: CGFloat = 122
  static let maxRows = 8
  static let fade: CGFloat = 12
}

struct PopupRows<Content: View>: View {
  let rowCount: Int
  let highlight: Int
  var follows = true
  @ViewBuilder let content: () -> Content

  @State private var offset: CGFloat = 0

  private var listHeight: CGFloat {
    CGFloat(min(rowCount, PopupMetrics.maxRows)) * PopupMetrics.rowHeight
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 0) { content() }
      }
      .frame(height: listHeight)
      .onScrollGeometryChange(for: CGFloat.self) {
        $0.contentOffset.y
      } action: { _, value in
        offset = value
      }
      .mask { fadeMask }
      .onChange(of: highlight) { _, row in
        if follows { reveal(row, using: proxy) }
      }
      .onAppear { reveal(highlight, using: proxy) }
    }
  }

  private func reveal(_ row: Int, using proxy: ScrollViewProxy) {
    let frame = CGRect(
      x: 0, y: CGFloat(row) * PopupMetrics.rowHeight - offset, width: 0,
      height: PopupMetrics.rowHeight)
    if let anchor = UnitPoint.revealing(
      frame, in: listHeight, clearingTop: PopupMetrics.fade, bottom: PopupMetrics.fade)
    {
      proxy.scrollTo(row, anchor: anchor)
    }
  }

  private var fadeMask: some View {
    let top = offset > 1
    let bottom = offset + listHeight < CGFloat(rowCount) * PopupMetrics.rowHeight - 1
    return VStack(spacing: 0) {
      LinearGradient(
        colors: [top ? .clear : .black, .black], startPoint: .top, endPoint: .bottom
      )
      .frame(height: PopupMetrics.fade)
      Color.black
      LinearGradient(
        colors: [.black, bottom ? .clear : .black], startPoint: .top, endPoint: .bottom
      )
      .frame(height: PopupMetrics.fade)
    }
  }
}

struct PopupCard: ViewModifier {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.displayScale) private var displayScale
  let width: CGFloat

  func body(content: Content) -> some View {
    content
      .frame(width: width)
      .background(fill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
          .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1 / displayScale)
      }
      .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
      .shadow(color: .black.opacity(0.20), radius: 18, y: 16)
  }

  private var fill: Color {
    colorScheme == .dark ? Color(white: 0.172) : Color.white
  }
}

extension View {
  func popupCard(width: CGFloat = PopupMetrics.width) -> some View {
    modifier(PopupCard(width: width))
  }
}

struct PopupSearchField: View {
  @Binding var text: String
  let placeholder: String
  let isFocused: Bool
  let onFocus: () -> Bool
  let make: () -> FocusableTextField

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        .frame(width: PopupMetrics.checkSlot)
        .accessibilityHidden(true)
      LineField(
        text: $text, placeholder: placeholder, isFocused: isFocused, onFocus: onFocus, make: make)
    }
    .padding(.horizontal, 8)
    .frame(height: 28)
    .background(
      Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
  }
}

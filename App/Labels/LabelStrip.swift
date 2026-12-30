import AppKit
import SwiftUI
import ThoughtsCore

enum LabelPick {
  case click
  case command
  case add
}

struct LabelStrip: View {
  let strip: LabelStripModel
  var onPick: (String?, LabelPick) -> Void = { _, _ in }
  var onRename: (String) -> Void = { _ in }
  var onDelete: (String) -> Void = { _ in }
  var onOpenMenu: () -> Void = {}
  var isMenuOpen = false
  var onOverflow: (Bool) -> Void = { _ in }
  @State private var scroll = StripScroll()
  @State private var frames: [String: CGRect] = [:]
  @State private var dragging: String?

  static let height: CGFloat = 24
  static let fade: CGFloat = 32
  static let nameCap: CGFloat = 120

  var body: some View {
    if strip.isShown {
      ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 0) {
            StripTab(
              text: String(localized: "All"), isSelected: strip.activeNames.isEmpty,
              onClick: { _ in onPick(nil, .click) }
            )
            .id(Self.allID)
            ForEach(strip.shownNames, id: \.self) { name in
              StripTab(
                text: name, matched: strip.hashPrefix,
                isSelected: strip.activeNames.contains(name),
                onClick: { additive in onPick(name, additive ? .command : .click) }
              )
              .accessibilityAction(named: String(localized: "Add to filter")) {
                onPick(name, .add)
              }
              .accessibilityAction(named: String(localized: "Move left")) {
                strip.nudge(name, by: -1)
              }
              .accessibilityAction(named: String(localized: "Move right")) {
                strip.nudge(name, by: 1)
              }
              .contextMenu {
                Button(String(localized: "Rename \u{201C}\(name)\u{201D}…")) { onRename(name) }
                Button(String(localized: "Delete \u{201C}\(name)\u{201D}")) { onDelete(name) }
              }
              .id(name)
              .opacity(dragging == name ? 0.5 : 1)
              .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(Self.space))
              } action: {
                frames[name] = $0
              }
              .simultaneousGesture(reorder(name))
            }
          }
          .padding(.horizontal, 4)
          .coordinateSpace(.named(Self.space))
          .onGeometryChange(for: CGFloat.self) {
            $0.size.width
          } action: {
            scroll.contentWidth = $0
          }
          .padding(.trailing, reserve)
        }
        .onScrollGeometryChange(for: CGFloat.self) {
          $0.contentOffset.x
        } action: { _, offset in
          scroll.offset = offset
        }
        .onGeometryChange(for: CGFloat.self) {
          $0.size.width
        } action: {
          scroll.viewportWidth = $0
        }
        .mask { fadeMask }
        .animation(nil, value: strip.shownNames)
        .onChange(of: scroll.overflows, initial: true) { onOverflow($1) }
        .onChange(of: StripPlacement(selected: strip.selected, prefix: strip.hashPrefix)) {
          old, new in
          if old.prefix == new.prefix {
            withAnimation(.easeOut(duration: 0.15)) { place(proxy) }
          } else {
            place(proxy)
          }
        }
        .task {
          if let name = strip.selected.last { proxy.scrollTo(name, anchor: .center) }
        }
      }
      .frame(height: Self.height)
      .background { StripWheel() }
      .overlay(alignment: .trailing) {
        if scroll.overflows {
          StripPin(count: hiddenCount, width: pinWidth, isOpen: isMenuOpen, onOpen: onOpenMenu)
        }
      }
    }
  }

  private var pinWidth: CGFloat { StripPin.width(forHiddenUpTo: strip.shownNames.count) }

  private var reserve: CGFloat { scroll.overflows ? pinWidth : 0 }

  private var hiddenCount: Int {
    StripOverflow.hiddenCount(
      frames: frames, names: strip.shownNames, offset: scroll.offset,
      visibleWidth: scroll.viewportWidth - reserve)
  }

  private func place(_ proxy: ScrollViewProxy) {
    let shown = strip.hashPrefix == nil ? strip.selected.last : nil
    proxy.scrollTo(shown ?? Self.allID, anchor: .center)
  }

  private static let allID = "\u{0}all"
  private static let space = "label-strip"

  private func reorder(_ name: String) -> some Gesture {
    DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.space))
      .onChanged { _ in
        if strip.hashPrefix == nil { dragging = name }
      }
      .onEnded { value in
        defer { dragging = nil }
        guard strip.hashPrefix == nil,
          let target = StripReorder.index(
            at: value.location.x, frames: frames, names: strip.names,
            visibleEdge: scroll.overflows
              ? scroll.offset + scroll.viewportWidth - reserve : .infinity)
        else { return }
        strip.move(name, to: target)
      }
  }

  private var fadeMask: some View {
    let leading = scroll.offset > 1
    let trailing = scroll.offset + scroll.viewportWidth - reserve < scroll.contentWidth - 1
    return HStack(spacing: 0) {
      LinearGradient(
        colors: [leading ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing
      )
      .frame(width: Self.fade)
      Rectangle().fill(.black)
      LinearGradient(
        colors: [.black, trailing ? .clear : .black], startPoint: .leading, endPoint: .trailing
      )
      .frame(width: Self.fade)
      Color.clear.frame(width: reserve)
    }
  }
}

private struct StripPlacement: Equatable {
  let selected: [String]
  let prefix: String?
}

struct StripScroll: Equatable {
  var offset: CGFloat = 0
  var contentWidth: CGFloat = 0
  var viewportWidth: CGFloat = 0

  var overflows: Bool { contentWidth > viewportWidth + 1 }
}

enum StripOverflow {
  static func hiddenCount(
    frames: [String: CGRect], names: [String], offset: CGFloat, visibleWidth: CGFloat
  ) -> Int {
    names.filter { name in
      guard let frame = frames[name] else { return false }
      return frame.minX < offset || frame.maxX > offset + visibleWidth
    }.count
  }
}

struct StripPin: View {
  @Environment(\.colorScheme) private var scheme
  let count: Int
  let width: CGFloat
  let isOpen: Bool
  let onOpen: () -> Void

  static func width(forHiddenUpTo count: Int) -> CGFloat {
    let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    let text = ceil(("+\(count)" as NSString).size(withAttributes: [.font: font]).width)
    return text + 4 + 8 + 8 + 12
  }

  var body: some View {
    Button(action: onOpen) {
      HStack(spacing: 4) {
        Text(verbatim: "+\(count)")
          .font(.system(size: 12).monospacedDigit())
          .fixedSize()
        StripChevron()
          .stroke(style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
          .frame(width: 8, height: 5)
          .scaleEffect(y: isOpen ? -1 : 1)
      }
      .foregroundStyle(isOpen ? StripTab.selectedColor(scheme) : StripTab.restingColor)
      .padding(.leading, 8)
      .padding(.trailing, 12)
      .frame(width: width, height: LabelStrip.height, alignment: .trailing)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help("Filter by label ⇧⌘L")
    .accessibilityLabel(String(localized: "More labels, \(count) hidden"))
  }
}

struct StripChevron: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    return path
  }
}

struct StripTab: View {
  @Environment(\.colorScheme) private var scheme
  let text: String
  var matched: String?
  let isSelected: Bool
  let onClick: (Bool) -> Void

  var body: some View {
    Button {
      onClick(NSApp.currentEvent?.modifierFlags.contains(.command) == true)
    } label: {
      label
        .font(.system(size: 12))
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: LabelStrip.nameCap)
        .padding(.horizontal, 8)
        .frame(height: LabelStrip.height)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(isSelected ? Self.selectedColor(scheme) : Self.restingColor)
    .help("Next label ⌃⇥")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private var label: Text {
    guard let matched, let length = Self.matchedLength(of: text, matched: matched) else {
      return Text(text)
    }
    return Text(String(text.prefix(length))).bold() + Text(String(text.dropFirst(length)))
  }

  static func matchedLength(of text: String, matched: String) -> Int? {
    let wanted = LabelRules.key(matched)
    return (0...text.count).first { LabelRules.key(String(text.prefix($0))) == wanted }
  }

  static func selectedColor(_ scheme: ColorScheme) -> Color {
    scheme == .dark
      ? Color(red: 0xE6 / 255, green: 0xE6 / 255, blue: 0xE6 / 255)
      : Color(red: 0x15 / 255, green: 0x15 / 255, blue: 0x15 / 255)
  }

  static let restingColor = Color(red: 0x8A / 255, green: 0x8A / 255, blue: 0x8A / 255)
}

enum StripReorder {
  static func index(
    at x: CGFloat, frames: [String: CGRect], names: [String], visibleEdge: CGFloat = .infinity
  ) -> Int? {
    guard x < visibleEdge else { return nil }
    if let hit = names.firstIndex(where: { frames[$0].map { $0.minX <= x && x < $0.maxX } == true })
    {
      return hit
    }
    let known = names.compactMap { frames[$0] }
    guard let first = known.first, let last = known.last else { return nil }
    if x < first.minX { return 0 }
    if x >= last.maxX { return names.count - 1 }
    return nil
  }
}

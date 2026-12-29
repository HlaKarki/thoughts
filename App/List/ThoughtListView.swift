import SwiftUI
import ThoughtsCore

struct ThoughtListView: View {
  let model: ListModel
  @State private var position = ScrollPosition()
  @State private var waiting: RevealRequest?

  static let rowSpacing: CGFloat = 4
  static let fadeHeight: CGFloat = 24
  private static let topPadding: CGFloat = 4
  private static let bottomPadding: CGFloat = 8
  private static let buildWait = Duration.milliseconds(50)

  var body: some View {
    GeometryReader { proxy in
      ScrollViewReader { scroller in
        ScrollView {
          LazyVStack(spacing: Self.rowSpacing) {
            ForEach(model.visible, id: \.fileName) { entry in
              row(for: entry, in: proxy.size.height, using: scroller)
            }
          }
          .padding(.top, Self.topPadding)
          .padding(.bottom, Self.bottomPadding)
          .padding(.horizontal, 12)
          .frame(minHeight: proxy.size.height, alignment: .bottom)
          .background { PanelGrabArea() }
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom)
        .modifier(BottomFade(height: Self.fadeHeight))
        .onScrollGeometryChange(for: ListViewport.self, of: ListViewport.init) { old, new in
          guard old.atBottom,
            new.height != old.height
              || (new.top == old.top && new.contentHeight != old.contentHeight)
          else { return }
          position.scrollTo(edge: .bottom)
        }
        .onChange(of: model.addedCount) {
          position.scrollTo(edge: .bottom)
        }
        .onChange(of: model.selection.last) {
          guard model.followsCursor, let name = model.selection.last else { return }
          reveal(name, in: proxy.size.height, using: scroller)
        }
        .onChange(of: model.editing?.name) {
          guard let name = model.editing?.name else { return }
          reveal(name, in: proxy.size.height, using: scroller)
        }
      }
    }
  }

  private func reveal(_ name: String, in height: CGFloat, using scroller: ScrollViewProxy) {
    let request = RevealRequest(name: name, serial: (waiting?.serial ?? 0) + 1)
    waiting = request
    scroller.scrollTo(name, anchor: nil)
    Task {
      try? await Task.sleep(for: Self.buildWait)
      guard waiting == request else { return }
      waiting = nil
      if model.hover.frame(of: name) == nil { scroller.scrollTo(name, anchor: .center) }
    }
  }

  private func settle(
    _ name: String, at row: CGRect, in height: CGFloat, using scroller: ScrollViewProxy
  ) {
    waiting = nil
    let shown = model.visible
    guard
      let anchor = UnitPoint.revealing(
        row, in: height,
        clearingTop: name == shown.first?.fileName ? Self.topPadding : 0,
        bottom: name == shown.last?.fileName ? Self.bottomPadding : Self.fadeHeight)
    else { return }
    scroller.scrollTo(name, anchor: anchor)
  }

  @ViewBuilder
  private func row(
    for entry: ThoughtEntry, in height: CGFloat, using scroller: ScrollViewProxy
  ) -> some View {
    let name = entry.fileName
    let request = waiting?.name == name ? waiting?.serial : nil
    let selected = model.selection.contains(name)
    let hovered = model.hoveredRow == name
    let time = timeLabel(for: entry)
    let editing = model.editing?.name == name
    Group {
      switch entry {
      case .thought(let thought) where editing:
        EditRow(thought: thought, time: time, list: model)
      case .thought(let thought):
        ThoughtRow(
          thought: thought, time: time, selected: selected, hovered: hovered,
          terms: model.isSearching ? model.searchTerms : nil,
          imageExcerpt: model.imageExcerpts[thought.id.rawValue],
          hiddenLabels: Set(model.strip.activeNames.map(LabelRules.key))
        )
        .onDrag { model.dragProvider(for: thought) }
      case .malformed(let file, let reason):
        WarningRow(
          fileName: file.lastPathComponent, reason: reason, time: time, selected: selected,
          hovered: hovered)
      }
    }
    .id(name)
    .onGeometryChange(for: RowPlacement.self) {
      RowPlacement(frame: $0.frame(in: .named(RowHover.space)), request: request)
    } action: { placement in
      model.hover.place(name, at: placement.frame)
      guard placement.request != nil, waiting?.name == name else { return }
      settle(name, at: placement.frame, in: height, using: scroller)
    }
    .onDisappear { model.hover.place(name, at: nil) }
    .onTapGesture(count: 2) {
      guard !editing else { return }
      model.select(name, extend: false)
      model.perform(.edit)
    }
    .simultaneousGesture(
      TapGesture().onEnded {
        guard !editing else { return }
        let flags = NSEvent.modifierFlags
        model.select(name, extend: flags.contains(.shift), toggle: flags.contains(.command))
      }
    )
    .overlay {
      if !editing {
        RightClickCatcher {
          if !model.selection.contains(name) { model.select(name, extend: false) }
          model.focus = .list
          model.perform(.actionsMenu)
        }
      }
    }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private struct RevealRequest: Equatable {
    let name: String
    let serial: Int
  }

  private struct RowPlacement: Equatable {
    let frame: CGRect
    let request: Int?
  }

  private struct BottomFade: ViewModifier {
    let height: CGFloat
    @State private var depth: CGFloat = 0

    func body(content: Content) -> some View {
      content
        .onScrollGeometryChange(for: CGFloat.self) {
          min(max($0.contentSize.height - $0.visibleRect.maxY, 0), height)
        } action: { _, hidden in
          depth = hidden
        }
        .mask {
          VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
              .frame(height: depth)
          }
        }
    }
  }

  private struct ListViewport: Equatable {
    let top: CGFloat
    let height: CGFloat
    let contentHeight: CGFloat
    let atBottom: Bool

    init(_ geometry: ScrollGeometry) {
      top = geometry.contentOffset.y
      height = geometry.containerSize.height
      contentHeight = geometry.contentSize.height
      atBottom = geometry.visibleRect.maxY >= geometry.contentSize.height - 1
    }
  }

  private func timeLabel(for entry: ThoughtEntry) -> String {
    guard let date = model.date(of: entry) else { return "" }
    return RowTime.label(for: date, now: model.now, calendar: .current, locale: .current)
  }
}

import SwiftUI
import ThoughtsCore

struct ThoughtListView: View {
  let model: ListModel
  @State private var position = ScrollPosition()
  @State private var kept = KeptRow()
  @State private var filter = RowFilter()

  static let rowSpacing: CGFloat = 4
  static let fadeHeight: CGFloat = 24
  private static let topPadding: CGFloat = 4
  private static let bottomPadding: CGFloat = 8
  private static let buildWait = Duration.milliseconds(50)
  private static let restoreTries = 10

  var body: some View {
    let shown = model.visible
    let ends = Ends(first: shown.first?.fileName, last: shown.last?.fileName)
    GeometryReader { proxy in
      ScrollViewReader { scroller in
        ScrollView {
          LazyVStack(spacing: Self.rowSpacing) {
            ForEach(shown, id: \.fileName) { entry in
              row(for: entry, in: proxy.size.height, ends: ends, using: scroller)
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
          guard let name = model.selection.last else { return kept.forget() }
          if model.followsCursor {
            bring(name, within: proxy.size.height, ends: ends, using: scroller)
          }
        }
        .onChange(of: model.editing?.name) { edited, editing in
          if let editing {
            bring(editing, within: proxy.size.height, ends: ends, using: scroller)
          } else if let edited {
            restore(after: edited, within: proxy.size.height, ends: ends, using: scroller)
          }
        }
        .onChange(of: model.strip.filterChanges, initial: true) {
          filter.labelChanges = model.strip.filterChanges
        }
        .onChange(of: model.matches, initial: true) {
          filter.search = model.searchText
        }
        .onChange(of: filter, initial: true) {
          if let name = model.selection.last {
            bring(name, within: proxy.size.height, ends: ends, using: scroller)
          }
        }
      }
    }
  }

  private func bring(
    _ name: String, within height: CGFloat, ends: Ends, using scroller: ScrollViewProxy
  ) {
    if !shows(name, within: height) { scroller.scrollTo(name, anchor: nil) }
    Task {
      try? await Task.sleep(for: Self.buildWait)
      guard model.selection.last == name else { return }
      if let row = model.hover.frame(of: name), shows(name, within: height) {
        settle(name, at: row, after: .arrived, in: height, ends: ends, using: scroller)
      } else {
        scroller.scrollTo(name, anchor: .center)
      }
    }
  }

  private func restore(
    after edited: String, within height: CGFloat, ends: Ends, using scroller: ScrollViewProxy
  ) {
    Task {
      for attempt in 1...Self.restoreTries {
        try? await Task.sleep(for: Self.buildWait)
        guard model.editing == nil else { return }
        let name = model.selection.last ?? edited
        if let row = model.hover.frame(of: name), shows(name, within: height) {
          if name == edited {
            settle(name, at: row, after: .arrived, in: height, ends: ends, using: scroller)
          }
          return
        }
        if attempt.isMultiple(of: 2) {
          position.scrollTo(edge: .bottom)
        } else {
          scroller.scrollTo(name, anchor: .center)
        }
      }
    }
  }

  private func shows(_ name: String, within height: CGFloat) -> Bool {
    model.hover.frame(of: name).map { $0.maxY > 0 && $0.minY < height } ?? false
  }

  private func settle(
    _ name: String, at row: CGRect, after change: KeptRow.Change, in height: CGFloat, ends: Ends,
    using scroller: ScrollViewProxy
  ) {
    let bottom = name == ends.last ? Self.bottomPadding : Self.fadeHeight
    let outgrown = model.editing?.name == name && row.height > height - bottom
    if outgrown, change == .grew { return }
    let top = name == ends.first ? Self.topPadding : 0
    guard
      let anchor = UnitPoint.revealing(
        row, in: height, clearingTop: outgrown ? -.infinity : top, bottom: bottom)
    else { return }
    scroller.scrollTo(name, anchor: anchor)
  }

  @ViewBuilder
  private func row(
    for entry: ThoughtEntry, in height: CGFloat, ends: Ends,
    using scroller: ScrollViewProxy
  ) -> some View {
    let name = entry.fileName
    let selected = model.selection.contains(name)
    let cursor = model.editing == nil && model.selection.last == name
    let filter = filter
    let hovered = model.hoveredRow == name
    let time = timeLabel(for: entry)
    let editing = model.editing?.name == name
    Group {
      switch entry {
      case .thought(let thought) where editing:
        EditRow(thought: thought, time: time, list: model) { position.scrollTo(y: $0) }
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
      let frame = $0.frame(in: .named(RowHover.space))
      let key =
        editing || cursor
        ? KeptRow.Key(name: name, filter: filter, editingHeight: editing ? frame.height : nil) : nil
      return RowPlacement(frame: frame, key: key)
    } action: { placement in
      model.hover.place(name, at: placement.frame)
      guard let key = placement.key,
        let change = kept.change(to: key, followsCursor: model.followsCursor)
      else { return }
      settle(name, at: placement.frame, after: change, in: height, ends: ends, using: scroller)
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

  private struct Ends {
    let first: String?
    let last: String?
  }

  private struct RowPlacement: Equatable {
    let frame: CGRect
    let key: KeptRow.Key?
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

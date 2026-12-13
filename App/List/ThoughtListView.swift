import SwiftUI
import ThoughtsCore

struct ThoughtListView: View {
  let model: ListModel
  @State private var position = ScrollPosition()

  static let rowSpacing: CGFloat = 4

  var body: some View {
    GeometryReader { proxy in
      ScrollViewReader { scroller in
        ScrollView {
          LazyVStack(spacing: Self.rowSpacing) {
            ForEach(model.visible, id: \.fileName) { entry in
              row(for: entry)
            }
          }
          .padding(.top, 4)
          .padding(.bottom, 8)
          .padding(.horizontal, 12)
          .frame(minHeight: proxy.size.height, alignment: .bottom)
          .background { PanelGrabArea() }
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom)
        .onScrollGeometryChange(for: ListViewport.self, of: ListViewport.init) { old, new in
          guard old.atBottom,
            new.height != old.height
              || (new.top == old.top && new.contentHeight != old.contentHeight)
          else { return }
          position.scrollTo(edge: .bottom)
        }
        .onChange(of: model.addedCount) {
          guard let last = model.visible.last else { return }
          scroller.scrollTo(last.fileName, anchor: .bottom)
        }
        .onChange(of: model.selection.last) {
          guard model.followsCursor, let name = model.selection.last else { return }
          scroller.scrollTo(name, anchor: nil)
        }
      }
    }
  }

  @ViewBuilder
  private func row(for entry: ThoughtEntry) -> some View {
    let name = entry.fileName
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
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .named(RowHover.space))
    } action: {
      model.hover.place(name, at: $0)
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

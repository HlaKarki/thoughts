import SwiftUI

struct PanelRootView: View {
  let preferences: Preferences
  @Bindable var list: ListModel
  @Bindable var input: InputModel
  var shared = SharedMenuItems(updates: UpdateMenuItem(), openSettings: nil, checkForUpdates: nil)
  @State private var inputBoxHeight = InputView.boxHeight
  @State private var stripBottom: CGFloat = 0

  var body: some View {
    VStack(spacing: 0) {
      header
      listArea
      composer
    }
    .frame(width: PanelController.width)
    .frame(maxHeight: .infinity)
    .coordinateSpace(.named(Self.space))
    .background { PanelBackground() }
    .overlay { menuLayer }
    .overlay { suggestionLayer }
    .overlay { pickerLayer }
    .overlay { labelMenuLayer }
    .overlay { nameLayer }
    .clipShape(RoundedRectangle(cornerRadius: PanelBackground.cornerRadius, style: .continuous))
    .background {
      KeyRoutingView { stroke in
        guard
          let command = KeyRouter.command(
            for: stroke, focus: list.focus, overlay: overlay,
            inputIsEmpty: input.text.isEmpty, hasAttachment: input.attachment != nil,
            labelIsSelected: !list.strip.selected.isEmpty,
            hashtagIsActive: list.strip.hashPrefix != nil)
        else { return false }
        list.perform(command)
        return true
      }
    }
    .animation(.easeOut(duration: PanelController.duration), value: list.isMenuOpen)
    .animation(.easeOut(duration: PanelController.duration), value: list.isPickerOpen)
    .animation(.easeOut(duration: PanelController.duration), value: list.isLabelMenuOpen)
    .animation(.easeOut(duration: PanelController.duration), value: list.isNameOpen)
    .animation(.easeOut(duration: PanelController.duration), value: input.attachment != nil)
    .animation(.easeOut(duration: PanelController.duration), value: input.isDropTargeted)
  }

  private var overlay: PanelOverlay {
    if list.isMenuOpen { return .menu }
    if list.isPickerOpen { return .picker }
    if list.isLabelMenuOpen { return .labelMenu }
    if list.isNameOpen { return .name }
    return list.focus == .input && input.suggestion != nil ? .suggestions : .none
  }

  @ViewBuilder
  private var suggestionLayer: some View {
    if let match = input.suggestion, overlay == .suggestions {
      ZStack(alignment: .bottomLeading) {
        Color.clear.allowsHitTesting(false)
        HashtagPopup(
          names: match.names, counts: match.names.map { input.thoughtCount(of: $0) },
          make: input.makeName, highlight: input.highlight,
          onPick: { input.pickSuggestion($0) }
        )
        .padding(.leading, HashtagPopup.leading)
        .padding(
          .bottom,
          max(
            HashtagPopup.bottom,
            Self.menuBottomInset + inputBoxHeight - InputView.boxHeight + 8))
      }
      .transition(.opacity)
    }
  }

  @ViewBuilder
  private var pickerLayer: some View {
    if let picker = list.picker {
      ZStack(alignment: .bottomLeading) {
        Color.clear
          .contentShape(Rectangle())
          .onTapGesture { list.perform(.pickerClose) }
        LabelPicker(list: list, picker: picker)
          .padding(.leading, PopupMetrics.leading)
          .padding(
            .bottom,
            max(
              PopupMetrics.bottom,
              Self.menuBottomInset + inputBoxHeight - InputView.boxHeight + 8))
      }
      .transition(.opacity)
    }
  }

  @ViewBuilder
  private var labelMenuLayer: some View {
    if let menu = list.labelMenu {
      ZStack(alignment: .topTrailing) {
        Color.clear
          .contentShape(Rectangle())
          .onTapGesture { list.perform(.labelMenuClose) }
        LabelFilterMenu(list: list, menu: menu)
          .padding(.trailing, Self.menuTrailingInset)
          .padding(.top, stripBottom + Self.labelMenuGap)
      }
      .transition(.opacity)
    }
  }

  @ViewBuilder
  private var nameLayer: some View {
    if let field = list.nameField {
      ZStack(alignment: .bottomLeading) {
        Color.clear
          .contentShape(Rectangle())
          .onTapGesture { list.perform(.nameClose) }
        LabelNameField(list: list, field: field)
          .padding(.leading, PopupMetrics.leading)
          .padding(
            .bottom,
            max(
              PopupMetrics.bottom,
              Self.menuBottomInset + inputBoxHeight - InputView.boxHeight + 8))
      }
      .transition(.opacity)
    }
  }

  @ViewBuilder
  private var menuLayer: some View {
    if list.isMenuOpen {
      ZStack(alignment: .bottomTrailing) {
        Color.clear
          .contentShape(Rectangle())
          .onTapGesture { list.closeMenu() }
        ActionsMenu(list: list)
          .padding(.trailing, 12)
          .padding(.bottom, Self.menuBottomInset + inputBoxHeight - InputView.boxHeight)
      }
      .transition(.opacity)
    }
  }

  static let menuBottomInset: CGFloat = 74
  static let menuTrailingInset: CGFloat = 12
  static let labelMenuGap: CGFloat = 4
  static let space = "panel"

  private var header: some View {
    VStack(spacing: 6) {
      HStack(spacing: 8) {
        SearchField(list: list)
        MoreMenu(
          preferences: preferences, shared: shared, onClearDone: { list.perform(.clearDone) },
          onNewLabel: { list.perform(.newLabel) })
      }
      .padding(.horizontal, 12)
      LabelStrip(
        strip: list.strip, onPick: { list.pick($0, $1) },
        onRename: { list.perform(.renameLabel($0)) },
        onDelete: { list.perform(.deleteLabel($0)) }, onOpenMenu: { list.openLabelMenu() },
        isMenuOpen: list.isLabelMenuOpen
      )
      .onGeometryChange(for: CGFloat.self) {
        $0.frame(in: .named(Self.space)).maxY
      } action: {
        stripBottom = $0
      }
    }
    .padding(.top, 12)
    .padding(.bottom, 10)
    .background { PanelGrabArea() }
  }

  @ViewBuilder
  private var listArea: some View {
    Group {
      if !list.visible.isEmpty {
        ThoughtListView(model: list)
          .mask { listFade }
      } else if let message = list.emptyFilterMessage {
        NoMatchesView(text: message)
          .allowsHitTesting(false)
          .background { PanelGrabArea() }
      } else if list.isSearching {
        NoMatchesView()
          .allowsHitTesting(false)
          .background { PanelGrabArea() }
      } else {
        EmptyListView(preferences: preferences)
          .allowsHitTesting(false)
          .background { PanelGrabArea() }
      }
    }
    .overlay {
      ListScrim()
        .opacity(input.attachment != nil && list.focus == .input ? 1 : 0)
        .animation(.easeOut(duration: PanelController.duration), value: list.focus == .input)
    }
    .overlay(alignment: .bottom) {
      if case .image(_, let preview) = input.attachment {
        AttachmentPreview(image: preview, onRemove: { input.removeAttachment() })
          .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(RowHover.space))
          } action: {
            list.hover.cover($0)
          }
          .onDisappear { list.hover.cover(nil) }
          .padding(.horizontal, 12)
          .padding(.bottom, AttachmentPreview.verticalInset)
          .transition(.opacity)
      }
    }
    .overlay {
      if input.isDropTargeted { DropTargetView().transition(.opacity) }
    }
    .overlay {
      PointerTracker { list.listPointerMoved(to: $0) }
        .allowsHitTesting(false)
    }
    .coordinateSpace(.named(RowHover.space))
  }

  private var listFade: some View {
    VStack(spacing: 0) {
      Color.black
      LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
        .frame(height: Self.fadeHeight)
    }
  }

  static let fadeHeight: CGFloat = 24

  private var composer: some View {
    InputView(list: list, input: input, boxHeight: $inputBoxHeight)
      .background { PanelGrabArea() }
  }
}

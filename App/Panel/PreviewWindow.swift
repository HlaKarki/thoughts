import AppKit
import SwiftUI
import ThoughtsCore

final class PreviewPanel: NSPanel {
  init(content: NSView) {
    super.init(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
      backing: .buffered,
      defer: true)
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    hidesOnDeactivate = false
    isMovable = false
    isReleasedWhenClosed = false
    animationBehavior = .none
    becomesKeyOnlyIfNeeded = true
    contentView = content
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

final class PreviewHostingView: NSHostingView<PreviewHost> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class PreviewWindowController {
  static let gap: CGFloat = 12
  static let measuringLimit = Duration.milliseconds(300)

  private let panel: PreviewPanel
  private let list: ListModel
  private let preferences: Preferences
  private let hosting: PreviewHostingView
  private let anchor: () -> (frame: CGRect, edge: PanelEdge)?
  private let screens: @MainActor () -> [ScreenFrames]
  private let visibility: AppVisibility
  private let reducesMotion: @MainActor () -> Bool
  private let realSize: @Sendable (URL) async -> CGSize?
  private var transition = 0
  private var measured: (url: URL, content: PreviewContent)?
  private var switches = false
  private var switchAwaitingSize: URL?
  private var shownSmallWhileMeasuring: URL?

  init(
    list: ListModel, preferences: Preferences,
    anchor: @escaping () -> (frame: CGRect, edge: PanelEdge)?,
    screens: @escaping @MainActor () -> [ScreenFrames] = ScreenList.live,
    visibility: AppVisibility = .live,
    realSize: @escaping @Sendable (URL) async -> CGSize? = PreviewImageLoader.realSize,
    reducesMotion: @escaping @MainActor () -> Bool = {
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
  ) {
    let hosting = PreviewHostingView(rootView: PreviewHost())
    hosting.sizingOptions = []
    self.list = list
    self.preferences = preferences
    self.realSize = realSize
    self.hosting = hosting
    self.panel = PreviewPanel(content: hosting)
    self.anchor = anchor
    self.screens = screens
    self.visibility = visibility
    self.reducesMotion = reducesMotion
  }

  var frame: CGRect { panel.frame }
  var alpha: CGFloat { panel.alphaValue }
  var isVisible: Bool { panel.isVisible }
  private(set) var loadedImage: URL?

  static func placement(
    beside panel: CGRect, edge: PanelEdge, in visible: CGRect,
    size: PreviewSize = .small, content: PreviewContent = .unreadable,
    height: (PreviewCardLayout) -> CGFloat
  ) -> PreviewPlacement {
    let leftEnd = min(panel.minX - gap, visible.maxX)
    let rightStart = max(panel.maxX + gap, visible.minX)
    let leftRoom = leftEnd - visible.minX
    let rightRoom = visible.maxX - rightStart
    let inward = edge == .right ? leftRoom : rightRoom
    let outward = edge == .right ? rightRoom : leftRoom
    let staysInward = inward >= PreviewCardLayout.fullWidth || inward >= outward
    let onLeft = staysInward == (edge == .right)
    let room = staysInward ? inward : outward
    var layout: PreviewCardLayout
    let hasRoom = room >= PreviewCardLayout.minimumWidth
    if hasRoom {
      layout = PreviewCardLayout(width: min(PreviewCardLayout.fullWidth, room).rounded(.down))
    } else {
      layout = PreviewCardLayout(
        width: min(PreviewCardLayout.minimumWidth, visible.width).rounded(.down))
    }
    func placed(_ layout: PreviewCardLayout, _ height: CGFloat, in bounds: CGRect) -> CGRect {
      let x = !hasRoom ? panel.minX + gap : onLeft ? leftEnd - layout.width : rightStart
      let fit = CGSize(width: layout.width, height: min(height, bounds.height))
      let y = panel.midY - fit.height / 2
      let origin = CGPoint(
        x: min(max(x, visible.minX), visible.maxX - fit.width),
        y: min(max(y, bounds.minY), bounds.maxY - fit.height))
      return CGRect(origin: origin, size: fit)
    }
    let tallest = min(panel.height, visible.height)
    var fitted = height(layout)
    if fitted > tallest {
      layout.mediaHeight = max(layout.mediaHeight - (fitted - tallest).rounded(.up), 0)
      fitted = height(layout)
    }
    let small = PreviewPlacement(frame: placed(layout, fitted, in: visible), layout: layout)
    let inset = visible.insetBy(dx: 0, dy: gap)
    guard hasRoom, inset.height >= small.frame.height,
      let larger = enlarged(
        layout, for: content, room: CGSize(width: room - gap, height: inset.height),
        height: height)
    else { return small }
    guard size == .full else {
      return PreviewPlacement(frame: small.frame, layout: layout, switches: true)
    }
    var frame = placed(larger, height(larger), in: inset)
    frame.origin.y = max(frame.minY.rounded(.down), visible.minY)
    return PreviewPlacement(frame: frame, layout: larger, switches: true)
  }

  private static func enlarged(
    _ small: PreviewCardLayout, for content: PreviewContent, room: CGSize,
    height: (PreviewCardLayout) -> CGFloat
  ) -> PreviewCardLayout? {
    var bare = small
    bare.mediaHeight = 0
    let mediaHeight = (room.height - height(bare)).rounded(.down)
    var larger = small
    switch content {
    case .unreadable:
      return nil
    case .text:
      larger.mediaHeight = max(mediaHeight, small.mediaHeight)
      return height(larger) > height(small) ? larger : nil
    case .picture(let real):
      let mediaWidth = (room.width - 2 * PreviewCardLayout.padding).rounded(.down)
      let scale = min(1, mediaWidth / real.width, mediaHeight / real.height)
      let smallScale = min(small.mediaWidth / real.width, small.mediaHeight / real.height)
      guard scale > smallScale else { return nil }
      let picture = CGSize(
        width: min(real.width * scale, mediaWidth), height: min(real.height * scale, mediaHeight))
      larger.picture = picture
      larger.width = max(small.width, picture.width.rounded(.up) + 2 * PreviewCardLayout.padding)
      larger.mediaHeight = max(small.mediaHeight, picture.height.rounded(.up))
      return larger
    }
  }

  static func height(of thought: Thought, layout: PreviewCardLayout) -> CGFloat {
    NSHostingView(rootView: PreviewView(thought: thought, image: nil, layout: layout))
      .fittingSize.height
  }

  func switchSize() {
    guard list.isPreviewing, let thought = list.previewThought else { return }
    guard content(of: thought) != nil else {
      switchOnceMeasured(thought.imageFileURL)
      return
    }
    guard switches else { return }
    preferences.previewSize = preferences.previewSize.other
    update(showing: thought)
  }

  private func switchOnceMeasured(_ url: URL?) {
    guard url != shownSmallWhileMeasuring else { return }
    switchAwaitingSize = switchAwaitingSize == url ? nil : url
  }

  func reposition() {
    guard panel.isVisible, list.isPreviewing else { return }
    update(showing: list.previewThought, animated: true)
  }

  func update(showing thought: Thought?, animated: Bool = false) {
    guard let thought, anchor() != nil else {
      hide()
      return
    }
    transition += 1
    if switchAwaitingSize != thought.imageFileURL { switchAwaitingSize = nil }
    if shownSmallWhileMeasuring != thought.imageFileURL { shownSmallWhileMeasuring = nil }
    let known = content(of: thought)
    if known != nil || preferences.previewSize == .small {
      place(thought, as: known ?? .unreadable, animated: animated)
    }
    if known == nil, let url = thought.imageFileURL { measure(url) }
    followContent()
  }

  private func content(of thought: Thought) -> PreviewContent? {
    guard let url = thought.imageFileURL else { return .text }
    return measured?.url == url ? measured?.content : nil
  }

  private func measure(_ url: URL) {
    let current = transition
    Task {
      let real = await realSize(url)
      guard transition == current, let thought = list.previewThought else { return }
      let content = real.map(PreviewContent.picture) ?? .unreadable
      measured = (url, content)
      shownSmallWhileMeasuring = nil
      place(thought, as: content)
      guard switchAwaitingSize == url else { return }
      switchAwaitingSize = nil
      switchSize()
    }
    guard preferences.previewSize == .full else { return }
    Task {
      try? await Task.sleep(for: Self.measuringLimit)
      guard transition == current, measured?.url != url, let thought = list.previewThought
      else { return }
      shownSmallWhileMeasuring = url
      place(thought, as: .unreadable)
    }
  }

  private func place(_ thought: Thought, as content: PreviewContent, animated: Bool = false) {
    guard let anchor = anchor(),
      let visible = ScreenList.visibleFrame(for: anchor.frame, among: screens())
    else {
      hide()
      return
    }
    let placed = Self.placement(
      beside: anchor.frame, edge: anchor.edge, in: visible, size: preferences.previewSize,
      content: content
    ) { Self.height(of: thought, layout: $0) }
    switches = placed.switches
    hosting.rootView = PreviewHost(
      thought: thought, layout: placed.layout, size: placed.frame.size,
      switchableSize: placed.switches ? preferences.previewSize : nil,
      onSwitch: { [list] in list.perform(.togglePreviewSize) },
      onImage: { [weak self] in self?.loadedImage = $0 })
    let wasHidden = !panel.isVisible
    let crosses =
      !wasHidden
      && ScreenList.movesOntoAnotherScreen(from: panel.frame, to: placed.frame, among: screens())
    let keepsSize = panel.frame.size == placed.frame.size
    if animated, keepsSize, !wasHidden, !crosses, !reduceMotion {
      slide(to: placed.frame)
    } else {
      panel.setFrameAtOnce(placed.frame, display: true)
    }
    panel.alphaValue = 1
    visibility.revealBeforeOrderingFront()
    panel.orderFront(nil)
  }

  private func followContent() {
    let current = transition
    withObservationTracking {
      _ = list.previewThought
    } onChange: { [weak self] in
      Task { @MainActor in
        guard let self, self.transition == current, self.list.isPreviewing else { return }
        self.list.settlePreview()
        if self.list.isPreviewing { self.update(showing: self.list.previewThought) }
      }
    }
  }

  func hide() {
    transition += 1
    measured = nil
    switchAwaitingSize = nil
    shownSmallWhileMeasuring = nil
    guard panel.isVisible else { return }
    panel.orderOut(nil)
    hosting.rootView = PreviewHost()
    hosting.layoutSubtreeIfNeeded()
  }

  private var reduceMotion: Bool { reducesMotion() }

  private func slide(to frame: CGRect) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = PanelController.duration
      context.timingFunction = CAMediaTimingFunction(name: .easeOut)
      panel.animator().setFrame(frame, display: true)
    }
  }
}

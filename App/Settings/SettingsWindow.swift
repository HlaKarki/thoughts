import AppKit
import SwiftUI

enum SettingsWindowFrame {
  static func fitting(
    frame: CGRect, contentHeight: CGFloat, titleBar: CGFloat, visible: CGRect
  ) -> CGRect {
    let height = min((contentHeight + titleBar).rounded(.up), visible.height)
    return CGRect(
      x: max(visible.minX, min(frame.minX, visible.maxX - frame.width)),
      y: max(visible.minY, min(frame.maxY - height, visible.maxY - height)),
      width: frame.width, height: height)
  }
}

@MainActor
final class SettingsWindowController {
  static let styleMask: NSWindow.StyleMask = [.titled, .closable]

  private var window: NSWindow?
  private var contentHeight: CGFloat?
  private var heightConstraint: NSLayoutConstraint?
  private var model: SettingsModel?
  private let makeModel: @MainActor () -> SettingsModel
  private let front: WindowFront
  private let returns: FrontReturn?
  private let notifications: NotificationCenter
  private let screens: @MainActor () -> [ScreenFrames]
  private var observers: [NSObjectProtocol] = []
  private var focusObserver: NSKeyValueObservation?

  init(
    front: WindowFront = .live, returns: FrontReturn? = nil,
    notifications: NotificationCenter = .default,
    screens: @escaping @MainActor () -> [ScreenFrames] = ScreenList.live,
    makeModel: @escaping @MainActor () -> SettingsModel
  ) {
    self.front = front
    self.returns = returns
    self.notifications = notifications
    self.screens = screens
    self.makeModel = makeModel
    observers = [
      notifications.addObserver(
        forName: NSWindow.willCloseNotification, object: nil, queue: .main
      ) { [weak self] note in
        let window = note.object.map { ObjectIdentifier($0 as AnyObject) }
        MainActor.assumeIsolated { self?.windowCloses(window) }
      },
      notifications.addObserver(
        forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.appBecomesActive() }
      },
    ]
  }

  isolated deinit {
    for observer in observers { notifications.removeObserver(observer) }
  }

  func show() {
    let model = self.model ?? makeSettingsModel()
    self.model = model
    model.refresh()
    let window = self.window ?? makeWindow(model: model)
    self.window = window
    measureAndFit(window)
    front.bring(window)
    model.isShown = true
  }

  private func measureAndFit(_ window: NSWindow) {
    window.layoutIfNeeded()
    fit(window)
    window.layoutIfNeeded()
  }

  private func fit(_ window: NSWindow) {
    guard let contentHeight,
      let visible = ScreenList.visibleFrame(for: window.frame, among: screens())
    else { return }
    let titleBar = window.frame.height - window.contentLayoutRect.height
    let frame = SettingsWindowFrame.fitting(
      frame: window.frame, contentHeight: contentHeight, titleBar: titleBar, visible: visible)
    window.setFrameTopLeftPoint(CGPoint(x: frame.minX, y: frame.maxY))
    heightConstraint?.constant = frame.height - titleBar
  }

  private func scrollToFocus(in window: NSWindow) {
    guard let focused = window.firstResponder as? NSView,
      !focused.visibleRect.contains(focused.bounds)
    else { return }
    focused.scrollToVisible(focused.bounds.insetBy(dx: 0, dy: -RowHeight.window))
  }

  private func windowCloses(_ closed: ObjectIdentifier?) {
    guard let window, closed == ObjectIdentifier(window) else { return }
    model?.isShown = false
  }

  private func appBecomesActive() {
    guard let window, front.isShown(window) else { return }
    model?.reread()
  }

  private func makeSettingsModel() -> SettingsModel {
    let model = makeModel()
    if let returns {
      model.hooks = returns.hooks { [weak self] in self?.returnToFront() }
    }
    return model
  }

  private func returnToFront() {
    guard let window else { return }
    front.bringIfShown(window)
  }

  func makeWindow(model: SettingsModel) -> NSWindow {
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: SettingsView.width, height: SettingsView.width),
      styleMask: Self.styleMask,
      backing: .buffered,
      defer: false)
    window.title = String(localized: "Thoughts Settings")
    window.isReleasedWhenClosed = false
    window.animationBehavior = .none
    let hosting = NSHostingView(
      rootView: SettingsView(
        model: model,
        onContentHeight: { [weak self, weak window] in
          guard let self, let window else { return }
          contentHeight = $0
          fit(window)
        }))
    hosting.sizingOptions = []
    window.contentView = hosting
    let height = hosting.heightAnchor.constraint(equalToConstant: SettingsView.width)
    height.isActive = true
    heightConstraint = height
    focusObserver = window.observe(\.firstResponder) { [weak self] window, _ in
      MainActor.assumeIsolated { self?.scrollToFocus(in: window) }
    }
    measureAndFit(window)
    window.center()
    return window
  }
}

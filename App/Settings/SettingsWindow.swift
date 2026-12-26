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
  private weak var keptFocus: NSView?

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
      observe(NSWindow.willCloseNotification) { controller, _ in
        controller.model?.isShown = false
      },
      observe(NSWindow.didResignKeyNotification) { controller, window in
        controller.keptFocus = window.firstResponder as? NSView
      },
      observe(NSWindow.didBecomeKeyNotification) { $0.restoreFocusClearedByRecorders(in: $1) },
      observe(NSWindow.didMoveNotification) { $0.fit($1, keepsItsCorner: true) },
      observeWhileOpen(NSApplication.didChangeScreenParametersNotification) { $0.fit($1) },
      observeWhileOpen(NSApplication.didBecomeActiveNotification) { controller, _ in
        controller.model?.reread()
      },
    ]
  }

  isolated deinit {
    for observer in observers { notifications.removeObserver(observer) }
  }

  private func observe(
    _ name: Notification.Name,
    _ react: @escaping @MainActor (SettingsWindowController, NSWindow) -> Void
  ) -> NSObjectProtocol {
    notifications.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
      let posted = note.object.map { ObjectIdentifier($0 as AnyObject) }
      MainActor.assumeIsolated {
        guard let self, let window = self.window, posted == ObjectIdentifier(window) else { return }
        react(self, window)
      }
    }
  }

  private func observeWhileOpen(
    _ name: Notification.Name,
    _ react: @escaping @MainActor (SettingsWindowController, NSWindow) -> Void
  ) -> NSObjectProtocol {
    notifications.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, let window = self.window, self.front.isShown(window) else { return }
        react(self, window)
      }
    }
  }

  func show() {
    let model = self.model ?? makeSettingsModel()
    self.model = model
    model.refresh()
    let window = self.window ?? makeWindow(model: model)
    self.window = window
    measureAndFit(window)
    if !front.isShown(window) { keptFocus = nil }
    front.bring(window)
    model.isShown = true
  }

  private func measureAndFit(_ window: NSWindow) {
    window.layoutIfNeeded()
    fit(window)
    window.layoutIfNeeded()
  }

  private func fit(_ window: NSWindow, keepsItsCorner: Bool = false) {
    let titleBar = window.frame.height - window.contentLayoutRect.height
    let titleBarFrame = window.frame.divided(atDistance: titleBar, from: .maxYEdge).slice
    guard let contentHeight,
      let visible = ScreenList.visibleFrame(for: titleBarFrame, among: screens())
    else { return }
    let frame = SettingsWindowFrame.fitting(
      frame: window.frame, contentHeight: contentHeight, titleBar: titleBar, visible: visible)
    if !keepsItsCorner { window.setFrameTopLeftPoint(CGPoint(x: frame.minX, y: frame.maxY)) }
    heightConstraint?.constant = frame.height - titleBar
  }

  private func scrollToFocus(in window: NSWindow) {
    guard let focused = window.firstResponder as? NSView, focused !== keptFocus,
      !focused.visibleRect.contains(focused.bounds)
    else { return }
    focused.scrollToVisible(focused.bounds.insetBy(dx: 0, dy: -RowHeight.window))
  }

  private func restoreFocusClearedByRecorders(in window: NSWindow) {
    Task {
      if let keptFocus, keptFocus.window === window, window.firstResponder === window {
        window.makeFirstResponder(keptFocus)
      }
      keptFocus = nil
    }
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

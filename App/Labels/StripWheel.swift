import AppKit
import SwiftUI

struct StripWheel: NSViewRepresentable {
  func makeNSView(context: Context) -> StripWheelView { StripWheelView() }

  func updateNSView(_ view: StripWheelView, context: Context) {}

  static func dismantleNSView(_ view: StripWheelView, coordinator: ()) {
    view.stop()
  }
}

final class StripWheelView: NSView {
  private var monitor: Any?

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    stop()
    guard window != nil else { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
      guard let self else { return event }
      return self.redirect(event)
    }
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }

  private func redirect(_ event: NSEvent) -> NSEvent? {
    guard event.window === window, bounds.contains(convert(event.locationInWindow, from: nil)),
      let sideways = Self.sideways(from: event), let scroller = horizontalScroller(at: event)
    else { return event }
    scroller.scrollWheel(with: sideways)
    return nil
  }

  private func horizontalScroller(at event: NSEvent) -> NSScrollView? {
    var pending = [window?.contentView].compactMap { $0 }
    while let view = pending.popLast() {
      if let scroller = view as? NSScrollView,
        let document = scroller.documentView, document.frame.height <= scroller.bounds.height + 1,
        scroller.convert(scroller.bounds, to: nil).contains(event.locationInWindow)
      {
        return scroller
      }
      pending += view.subviews
    }
    return nil
  }

  static func sideways(from event: NSEvent) -> NSEvent? {
    guard event.phase.isEmpty, event.momentumPhase.isEmpty, event.scrollingDeltaX == 0,
      event.scrollingDeltaY != 0
    else { return nil }
    let precise = event.hasPreciseScrollingDeltas
    let amount = precise ? event.scrollingDeltaY : event.deltaY
    guard let steps = Int32(exactly: amount.rounded(.awayFromZero)),
      let converted = CGEvent(
        scrollWheelEvent2Source: nil, units: precise ? .pixel : .line, wheelCount: 2, wheel1: 0,
        wheel2: steps, wheel3: 0)
    else { return nil }
    return NSEvent(cgEvent: converted)
  }
}

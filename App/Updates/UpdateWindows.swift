import AppKit

@MainActor
final class UpdateWindows {
  private let center: NotificationCenter
  private let front: WindowFront
  private let belongsToUpdater: @MainActor (NSWindow) -> Bool
  private var fronted: Set<ObjectIdentifier> = []
  private var observer: NSObjectProtocol?

  init(
    center: NotificationCenter = .default, front: WindowFront = .live,
    belongsToUpdater: @escaping @MainActor (NSWindow) -> Bool
  ) {
    self.center = center
    self.front = front
    self.belongsToUpdater = belongsToUpdater
  }

  var isWatching: Bool { observer != nil }

  func userAsked() {
    fronted = []
    guard observer == nil else { return }
    observer = center.addObserver(
      forName: NSWindow.didUpdateNotification, object: nil, queue: nil
    ) { [weak self] note in
      guard let window = note.object as? NSWindow else { return }
      MainActor.assumeIsolated { self?.updated(window) }
    }
  }

  func sessionEnded() {
    if let observer { center.removeObserver(observer) }
    observer = nil
    fronted = []
  }

  private func updated(_ window: NSWindow) {
    guard belongsToUpdater(window), front.isShown(window),
      fronted.insert(ObjectIdentifier(window)).inserted
    else { return }
    front.bring(window)
  }
}

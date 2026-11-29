import Foundation
import ThoughtsCore

actor ResourceWatch {
  enum Notice: Sendable, Equatable {
    case listChanged
    case updated(ThoughtID)
  }

  private struct Listener {
    var subscribed: Set<ThoughtID> = []
    let send: @Sendable (Notice) async -> Void
  }

  private struct Snapshot {
    var open: Set<ThoughtID> = []
    var versions: [ThoughtID: String] = [:]
  }

  private let environment: CommandEnvironment
  private let queue = DispatchQueue(label: "thoughts.mcp.resource-watch")
  private var listeners: [UUID: Listener] = [:]
  private var watcher: FolderWatcher?
  private var seen = Snapshot()

  init(environment: CommandEnvironment) {
    self.environment = environment
  }

  func begin(_ session: UUID, send: @escaping @Sendable (Notice) async -> Void) {
    guard listeners[session] == nil else { return }
    listeners[session] = Listener(send: send)
    if watcher == nil { try? startWatching() }
  }

  func subscribe(_ session: UUID, to id: ThoughtID) {
    listeners[session]?.subscribed.insert(id)
  }

  func unsubscribe(_ session: UUID, from id: ThoughtID) {
    listeners[session]?.subscribed.remove(id)
  }

  func end(_ session: UUID) {
    listeners[session] = nil
    guard listeners.isEmpty else { return }
    watcher?.stop()
    watcher = nil
  }

  private func startWatching() throws {
    let folder = try environment.location.resolve()
    let watcher = FolderWatcher(folder: folder, queue: queue) { [weak self] _ in
      Task { [weak self] in await self?.check() }
    }
    try watcher.start()
    self.watcher = watcher
    seen = try snapshot()
  }

  private func check() async {
    guard watcher != nil, let now = try? snapshot() else { return }
    let before = seen
    seen = now
    for listener in listeners.values {
      if now.open != before.open { await listener.send(.listChanged) }
      for id in listener.subscribed where now.versions[id] != before.versions[id] {
        await listener.send(.updated(id))
      }
    }
  }

  private func snapshot() throws -> Snapshot {
    let (_, index, sync) = try environment.open()
    _ = try sync.reconcile(nil)
    var snapshot = Snapshot()
    for case .thought(let thought) in try index.entries(includeCleared: true) {
      snapshot.versions[thought.id] = thought.version.token
      if thought.done == nil { snapshot.open.insert(thought.id) }
    }
    return snapshot
  }
}

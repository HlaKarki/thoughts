import Foundation
import Synchronization

public final class LiveIndex: @unchecked Sendable {
  private final class Inbox: Sendable {
    private let events = Mutex<[WatchEvent]>([])

    var hasEvents: Bool { events.withLock { !$0.isEmpty } }

    func add(_ new: [WatchEvent]) {
      events.withLock { $0.append(contentsOf: new) }
    }

    func take() -> [WatchEvent] {
      events.withLock { held in
        defer { held = [] }
        return held
      }
    }
  }

  private final class Session: @unchecked Sendable {
    let watcher: FolderWatcher
    let rowsSync: IndexSync
    let sync: IndexSync
    let store: ThoughtStore
    let cancellation: CancellationFlag
    let inbox: Inbox
    let root: String
    let onChange: @Sendable (Result<IndexChanges, ThoughtsError>) -> Void
    var active = true
    var recognitionDue = false
    var delivered: [ExactName: IndexState] = [:]

    init(
      watcher: FolderWatcher, rowsSync: IndexSync, sync: IndexSync, store: ThoughtStore,
      cancellation: CancellationFlag, inbox: Inbox, root: String,
      onChange: @escaping @Sendable (Result<IndexChanges, ThoughtsError>) -> Void
    ) {
      self.watcher = watcher
      self.rowsSync = rowsSync
      self.sync = sync
      self.store = store
      self.cancellation = cancellation
      self.inbox = inbox
      self.root = root
      self.onChange = onChange
    }
  }

  private let queueKey = DispatchSpecificKey<Void>()

  private let location: StorageLocation
  private let index: SearchIndex
  private let recognizer: (any TextRecognizing)?
  private let queue = DispatchQueue(label: "thoughts.live-index")
  private let eventQueue = DispatchQueue(label: "thoughts.live-index.events")
  private var session: Session?
  private let pending = Mutex<CancellationFlag?>(nil)
  private var handler: (@Sendable (Result<IndexChanges, ThoughtsError>) -> Void)?

  public init(location: StorageLocation, index: SearchIndex, recognizer: (any TextRecognizing)?) {
    self.location = location
    self.index = index
    self.recognizer = recognizer
    queue.setSpecific(key: queueKey, value: ())
  }

  deinit {
    session?.active = false
    session?.watcher.stop()
  }

  public func start(
    onChange: @escaping @Sendable (Result<IndexChanges, ThoughtsError>) -> Void
  ) throws {
    try onQueue {
      self.handler = onChange
      try self.begin(onChange)
    }
  }

  public func restart() throws {
    cancelRunningPass()
    try onQueue {
      guard let handler = self.handler else {
        throw ThoughtsError.io("The live index was never started")
      }
      self.end()
      try self.begin(handler)
    }
  }

  public func refresh() {
    queue.async { [weak self] in
      guard let self, let session = self.session, session.active else { return }
      let changes = self.deliver(session) {
        var changes = try session.rowsSync.reconcile(nil)
        try self.reportUndelivered(in: session, into: &changes)
        return changes
      }
      guard self.recognizer != nil, session.active, changes?.isEmpty == false else { return }
      session.recognitionDue = true
      self.recognize(session)
    }
  }

  public func stop() {
    cancelRunningPass()
    try? onQueue { self.end() }
  }

  private func onQueue(_ body: () throws -> Void) throws {
    if DispatchQueue.getSpecific(key: queueKey) != nil {
      try body()
    } else {
      try queue.sync(execute: body)
    }
  }

  private func cancelRunningPass() {
    pending.withLock { $0?.cancel() }
  }

  private func end() {
    guard let session else { return }
    session.cancellation.cancel()
    session.active = false
    session.watcher.stop()
    self.session = nil
  }

  private func begin(
    _ onChange: @escaping @Sendable (Result<IndexChanges, ThoughtsError>) -> Void
  ) throws {
    guard session == nil else { return }
    let folder = try location.resolve()
    let store = ThoughtStore(folder: folder)
    let inbox = Inbox()
    let cancellation = CancellationFlag { inbox.hasEvents }
    var sync = IndexSync(store: store, index: index, recognizer: recognizer)
    sync.cancellation = cancellation
    let watcher = FolderWatcher(folder: folder, latency: 0.2, queue: eventQueue) {
      [weak self] events in
      inbox.add(events)
      guard let self else { return }
      self.queue.async { [weak self] in self?.drain(inbox) }
    }
    try watcher.start()
    let session = Session(
      watcher: watcher,
      rowsSync: IndexSync(store: store, index: index, recognizer: nil),
      sync: sync,
      store: store,
      cancellation: cancellation,
      inbox: inbox,
      root: FolderWatcher.canonicalPath(folder),
      onChange: onChange)
    self.session = session
    pending.withLock { $0 = cancellation }
    queue.async { [weak self] in
      guard let self, session.active else { return }
      self.deliver(session) { try session.rowsSync.reconcile(nil) }
      guard self.recognizer != nil else { return }
      session.recognitionDue = true
      self.recognize(session)
    }
  }

  private func drain(_ inbox: Inbox) {
    guard let session, session.active, session.inbox === inbox else { return }
    let events = inbox.take()
    guard !events.isEmpty else { return }
    let changes = deliver(session) {
      guard let files = try self.files(for: events, in: session) else {
        return try session.rowsSync.reconcile(nil)
      }
      guard !files.isEmpty else { return IndexChanges() }
      var changes = try session.rowsSync.reconcile(files)
      try self.reportOutsideChanges(of: files, in: session, into: &changes)
      return changes
    }
    guard recognizer != nil, session.active else { return }
    if session.recognitionDue || changes?.isEmpty == false {
      session.recognitionDue = true
      queue.async { [weak self] in self?.recognize(session) }
    }
  }

  private func recognize(_ session: Session) {
    guard session.active, session.recognitionDue else { return }
    session.recognitionDue = false
    deliver(session) { try session.sync.recognizePending() }
    if session.active, session.inbox.hasEvents { session.recognitionDue = true }
  }

  @discardableResult
  private func deliver(_ session: Session, _ work: () throws -> IndexChanges) -> IndexChanges? {
    let result: Result<IndexChanges, ThoughtsError>
    do {
      result = .success(try work())
    } catch let error as ThoughtsError {
      result = .failure(error)
    } catch {
      result = .failure(.io(error.localizedDescription))
    }
    guard session.active else { return nil }
    guard case .success(let changes) = result else {
      session.onChange(result)
      return nil
    }
    if !changes.isEmpty {
      session.delivered = (try? index.states()) ?? [:]
      session.onChange(result)
    }
    return changes
  }

  private func reportUndelivered(
    in session: Session, into changes: inout IndexChanges
  ) throws {
    let states = try index.states()
    for (name, state) in states
    where !changes.touches(name.value) && session.delivered[name] != state {
      changes.updated.append(name.value)
    }
    for name in session.delivered.keys
    where states[name] == nil && !changes.removed.contains(name.value) {
      changes.removed.append(name.value)
    }
    changes.updated.sort()
    changes.removed.sort()
  }

  private func reportOutsideChanges(
    of files: [URL], in session: Session, into changes: inout IndexChanges
  ) throws {
    let states = try index.states()
    let listed = try session.store.markdownNames()
    let key = IndexSync.ReconcilePlan.folded
    for name in Set(files.map(\.lastPathComponent)).sorted() where IndexSync.isMarkdownName(name) {
      if changes.touches(name) { continue }
      let wanted = key(name)
      let matching = states.filter { key($0.key.value) == wanted }
      if !matching.isEmpty {
        for (row, state) in matching
        where !changes.touches(row.value) && session.delivered[row] != state {
          changes.updated.append(row.value)
        }
      } else if !listed.contains(where: { key($0) == wanted }) {
        changes.removed.append(name)
      }
    }
    changes.updated.sort()
    changes.removed.sort()
  }

  private func files(for events: [WatchEvent], in session: Session) throws -> [URL]? {
    var files: [String] = []
    var documents: [String]?
    for event in events {
      if event.forcesFullScan { return nil }
      guard event.url.deletingLastPathComponent().path == session.root else { continue }
      let name = event.url.lastPathComponent
      if IndexSync.isMarkdownName(name) {
        files.append(name)
        continue
      }
      let all = try documents ?? session.store.markdownNames()
      documents = all
      let base = IndexSync.ReconcilePlan.folded((name as NSString).deletingPathExtension)
      let partners = all.filter {
        IndexSync.ReconcilePlan.folded(($0 as NSString).deletingPathExtension) == base
      }
      if partners.isEmpty { return nil }
      files.append(contentsOf: partners)
    }
    return Set(files).sorted().map { session.store.folder.appendingPathComponent($0) }
  }
}

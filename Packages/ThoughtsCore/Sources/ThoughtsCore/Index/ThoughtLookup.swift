import Foundation

public struct ThoughtLookup: Sendable {
  private let store: ThoughtStore
  private let index: SearchIndex
  private let sync: IndexSync

  public init(store: ThoughtStore, index: SearchIndex, sync: IndexSync) {
    self.store = store
    self.index = index
    self.sync = sync
  }

  public func find(_ idOrPrefix: String, allowsPrefix: Bool = true) throws -> Thought {
    if let thought = try indexed(idOrPrefix) ?? indexed(idOrPrefix.lowercased()) { return thought }
    _ = try sync.reconcile(nil)
    let thoughts = try index.entries(includeCleared: true).compactMap { entry -> Thought? in
      if case .thought(let thought) = entry { return thought }
      return nil
    }
    let match = try Self.match(idOrPrefix, in: thoughts, allowsPrefix: allowsPrefix)
    guard case .thought(let current) = try store.entry(at: match.file) else {
      throw ThoughtsError.changedOnDisk(match.id)
    }
    return current
  }

  static func match(
    _ idOrPrefix: String, in thoughts: [Thought], allowsPrefix: Bool = true
  ) throws -> Thought {
    let lowered = idOrPrefix.lowercased()
    for candidate in [idOrPrefix, lowered] {
      if let exact = thoughts.first(where: { $0.id.rawValue == candidate }) { return exact }
    }
    guard allowsPrefix, idOrPrefix.count >= 4 else { throw ThoughtsError.notFound(idOrPrefix) }
    let matches = [idOrPrefix, lowered].lazy
      .map { prefix in thoughts.filter { $0.id.rawValue.hasPrefix(prefix) } }
      .first { !$0.isEmpty }
    guard let matches, let first = matches.first else {
      throw ThoughtsError.notFound(idOrPrefix)
    }
    guard matches.count == 1 else {
      throw ThoughtsError.ambiguous(idOrPrefix, matches.map(\.id))
    }
    return first
  }

  private func indexed(_ rawID: String) throws -> Thought? {
    guard let id = ThoughtID(rawValue: rawID), let name = try index.file(of: id),
      case .thought(let thought)? = try? store.entry(
        at: store.folder.appendingPathComponent(name)),
      thought.id == id
    else { return nil }
    return thought
  }
}

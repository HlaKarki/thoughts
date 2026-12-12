import Foundation
import Observation
import ThoughtsCore

struct LabelStripStore {
  var load: () throws -> [String]
  var save: ([String]) throws -> Void

  static func catalog(_ catalog: LabelCatalog, folder: @escaping () throws -> URL)
    -> LabelStripStore
  {
    LabelStripStore(
      load: { try catalog.order(for: folder()) },
      save: { try catalog.setOrder($0, for: folder()) })
  }
}

struct StripState: Sendable, Equatable {
  var names: [String]
  var selected: [String]
}

@MainActor
@Observable
final class LabelStripModel {
  private(set) var names: [String]
  private(set) var selected: [String] = [] {
    didSet {
      guard selected != oldValue else { return }
      held = []
      onSelectionChange()
    }
  }
  var hashPrefix: String? {
    didSet { if hashPrefix != oldValue { held = [] } }
  }
  private(set) var held: Set<String> = []

  @ObservationIgnored private let store: LabelStripStore?
  @ObservationIgnored var onFailure: (String) -> Void
  @ObservationIgnored var onSelectionChange: () -> Void = {}
  @ObservationIgnored private var hasLoaded = false
  @ObservationIgnored private var suppressed: Set<String> = []

  init(
    names: [String] = [], store: LabelStripStore? = nil,
    onFailure: @escaping (String) -> Void = { _ in }
  ) {
    self.names = names
    self.store = store
    self.onFailure = onFailure
    hasLoaded = store == nil
  }

  var isShown: Bool { !names.isEmpty }

  var matchingNames: [String]? {
    hashPrefix.map { HashtagToken.matching($0, in: names) }
  }

  var shownNames: [String] { matchingNames ?? names }

  var activeNames: [String] {
    matchingNames ?? selected
  }

  var isFiltering: Bool { !activeNames.isEmpty }

  var defaultPicked: [String] {
    selected.count == 1 ? selected : []
  }

  func reloadSaved() {
    hasLoaded = store == nil
  }

  func refresh(from entries: [ThoughtEntry]) {
    var saved = names
    if !hasLoaded, let store {
      do {
        saved = try store.load()
      } catch {
        onFailure(error.localizedDescription)
      }
      hasLoaded = true
    }
    let found = entries.compactMap { $0.thought?.tags }
    let next = LabelCatalog.strip(saved: saved, found: found).filter {
      !suppressed.contains(LabelRules.key($0))
    }
    if next != saved { persist(next) }
    if next != names { names = next }
    let known = Set(next.map(LabelRules.key))
    let kept = selected.filter { known.contains(LabelRules.key($0)) }
    if kept != selected { selected = kept }
  }

  var state: StripState { StripState(names: names, selected: selected) }

  func restore(_ state: StripState) {
    selected = state.selected
    guard state.names != names else { return }
    names = state.names
    persist(state.names)
  }

  func suppress(_ name: String) {
    suppressed.insert(LabelRules.key(name))
  }

  func releaseSuppressed() {
    suppressed = []
  }

  func select(_ name: String?) {
    guard let name else {
      selected = []
      return
    }
    selected = selected == [name] ? [] : [name]
  }

  func choose(_ name: String) {
    selected = [name]
  }

  func toggle(_ name: String) {
    if selected.contains(name) {
      selected.removeAll { $0 == name }
    } else {
      selected.append(name)
    }
  }

  func add(_ name: String) {
    guard !names.contains(where: { LabelRules.key($0) == LabelRules.key(name) }) else { return }
    names.append(name)
    persist(names)
  }

  func apply(_ edit: LabelEdit) {
    switch edit {
    case .set(_, let add, _):
      for name in add { self.add(name) }
    case .rename(let from, let to):
      rename(from, to: to)
    case .delete(let name):
      remove(name)
    }
  }

  private func rename(_ from: String, to: String) {
    let fromKey = LabelRules.key(from)
    let toKey = LabelRules.key(to)
    guard let index = names.firstIndex(where: { LabelRules.key($0) == fromKey }) else {
      add(to)
      return
    }
    var next = names
    if fromKey != toKey, names.contains(where: { LabelRules.key($0) == toKey }) {
      next.remove(at: index)
      selected = selected.filter { LabelRules.key($0) != fromKey }
    } else {
      next[index] = to
      selected = selected.map { LabelRules.key($0) == fromKey ? to : $0 }
    }
    names = next
    persist(next)
  }

  private func remove(_ name: String) {
    let key = LabelRules.key(name)
    let next = names.filter { LabelRules.key($0) != key }
    selected = selected.filter { LabelRules.key($0) != key }
    guard next != names else { return }
    names = next
    persist(next)
  }

  func step(_ delta: Int) {
    guard isShown, hashPrefix == nil else { return }
    let count = names.count + 1
    let current = selected.count == 1 ? (names.firstIndex(of: selected[0]) ?? -1) + 1 : 0
    let next = ((current + delta) % count + count) % count
    selected = next == 0 ? [] : [names[next - 1]]
  }

  func move(_ name: String, to index: Int) {
    guard let from = names.firstIndex(of: name) else { return }
    var next = names
    next.remove(at: from)
    next.insert(name, at: min(max(index, 0), next.count))
    guard next != names else { return }
    names = next
    persist(next)
  }

  func admits(_ thought: Thought, name: String) -> Bool {
    let active = activeNames
    if active.isEmpty || held.contains(name) { return true }
    let wanted = Set(active.map(LabelRules.key))
    return thought.tags.contains { wanted.contains(LabelRules.key($0)) }
  }

  func admitsOther(name: String) -> Bool {
    activeNames.isEmpty || held.contains(name)
  }

  func holdVisible(_ names: some Sequence<String>) {
    guard isFiltering else { return }
    held.formUnion(names)
  }

  private func persist(_ order: [String]) {
    guard let store else { return }
    do {
      try store.save(order)
    } catch {
      onFailure(error.localizedDescription)
    }
  }
}

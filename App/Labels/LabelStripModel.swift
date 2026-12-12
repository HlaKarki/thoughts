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
    let next = LabelCatalog.strip(saved: saved, found: found)
    if next != saved { persist(next) }
    if next != names { names = next }
    let known = Set(next.map(LabelRules.key))
    let kept = selected.filter { known.contains(LabelRules.key($0)) }
    if kept != selected { selected = kept }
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
    }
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

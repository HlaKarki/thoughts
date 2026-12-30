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

enum StripOp: Sendable, Equatable {
  case rename(from: String, to: String)
  case delete(String)
  case insert(String, at: Int, selected: Bool)
}

@MainActor
@Observable
final class LabelStripModel {
  private(set) var names: [String] {
    didSet { if names != oldValue { onNamesChange() } }
  }
  private(set) var selected: [String] = [] {
    didSet {
      guard selected != oldValue else { return }
      filterDidChange()
      onSelectionChange()
    }
  }
  var hashPrefix: String? {
    didSet { if hashPrefix != oldValue { filterDidChange() } }
  }
  private(set) var filterChanges = 0
  private var justSaved: [String: Set<String>] = [:]

  @ObservationIgnored private let store: LabelStripStore?
  @ObservationIgnored var onFailure: (String) -> Void
  @ObservationIgnored var onSelectionChange: () -> Void = {}
  @ObservationIgnored var onFilterChange: () -> Void = {}
  @ObservationIgnored var onNamesChange: () -> Void = {}
  @ObservationIgnored var onOp: (StripOp) -> Void = { _ in }
  @ObservationIgnored private var hasLoaded = false
  @ObservationIgnored private var suppressed: [String: Int] = [:]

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
      suppressed[LabelRules.key($0), default: 0] == 0
    }
    if next != saved { persist(next) }
    if next != names { names = next }
    let known = Set(next.map(LabelRules.key))
    let kept = selected.filter { known.contains(LabelRules.key($0)) }
    if kept != selected { selected = kept }
  }

  func suppress(_ name: String) {
    suppressed[LabelRules.key(name), default: 0] += 1
  }

  func release(_ name: String) {
    let key = LabelRules.key(name)
    guard let count = suppressed[key] else { return }
    suppressed[key] = count > 1 ? count - 1 : nil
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

  @discardableResult
  func apply(_ edit: LabelEdit) -> StripOp? {
    switch edit {
    case .set(_, let add, _):
      for name in add { self.add(name) }
      return nil
    case .rename(let from, let to):
      return perform(.rename(from: from, to: to))
    case .delete(let name):
      return perform(.delete(name))
    }
  }

  @discardableResult
  func perform(_ op: StripOp) -> StripOp {
    onOp(op)
    return switch op {
    case .rename(let from, let to): rename(from, to: to)
    case .delete(let name): remove(name)
    case .insert(let name, let index, let isSelected): insert(name, at: index, selected: isSelected)
    }
  }

  private func rename(_ from: String, to: String) -> StripOp {
    let fromKey = LabelRules.key(from)
    let toKey = LabelRules.key(to)
    guard let index = names.firstIndex(where: { LabelRules.key($0) == fromKey }) else {
      add(to)
      return .rename(from: to, to: from)
    }
    let stored = names[index]
    var next = names
    let inverse: StripOp
    if fromKey != toKey, names.contains(where: { LabelRules.key($0) == toKey }) {
      let wasSelected = selected.contains { LabelRules.key($0) == fromKey }
      next.remove(at: index)
      selected = selected.filter { LabelRules.key($0) != fromKey }
      inverse = .insert(stored, at: index, selected: wasSelected)
    } else {
      next[index] = to
      let saved = (justSaved, filterChanges)
      selected = selected.map { LabelRules.key($0) == fromKey ? to : $0 }
      (justSaved, filterChanges) = saved
      inverse = .rename(from: to, to: stored)
    }
    names = next
    persist(next)
    return inverse
  }

  private func remove(_ name: String) -> StripOp {
    let key = LabelRules.key(name)
    let index = names.firstIndex { LabelRules.key($0) == key }
    let wasSelected = selected.contains { LabelRules.key($0) == key }
    let stored = index.map { names[$0] } ?? name
    let next = names.filter { LabelRules.key($0) != key }
    selected = selected.filter { LabelRules.key($0) != key }
    if next != names {
      names = next
      persist(next)
    }
    return .insert(stored, at: index ?? names.count, selected: wasSelected)
  }

  private func insert(_ name: String, at index: Int, selected isSelected: Bool) -> StripOp {
    let key = LabelRules.key(name)
    guard !names.contains(where: { LabelRules.key($0) == key }) else { return .delete(name) }
    var next = names
    next.insert(name, at: min(max(index, 0), next.count))
    names = next
    persist(next)
    if isSelected { selected.append(name) }
    return .delete(name)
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

  func addToFilter(_ name: String) {
    if !selected.contains(name) { toggle(name) }
  }

  func nudge(_ name: String, by delta: Int) {
    guard hashPrefix == nil, let from = names.firstIndex(of: name) else { return }
    move(name, to: from + delta)
  }

  private func filterDidChange() {
    justSaved = [:]
    filterChanges += 1
    onFilterChange()
  }

  func admits(_ thought: Thought, name: String) -> Bool {
    let active = activeNames
    if active.isEmpty { return true }
    let carried = Set(thought.tags.map(LabelRules.key))
    if justSaved[name] == carried { return true }
    return !carried.isDisjoint(with: active.map(LabelRules.key))
  }

  func admitsOther(name: String) -> Bool {
    activeNames.isEmpty || justSaved[name] != nil
  }

  func keepSaved(_ name: String, tags: [String]) {
    guard isFiltering else { return }
    justSaved[name] = Set(tags.map(LabelRules.key))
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

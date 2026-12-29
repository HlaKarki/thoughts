import Foundation
import Observation
import ThoughtsCore

enum CheckState: Equatable {
  case on
  case off
  case mixed
}

struct PickerItem: Equatable {
  let name: String
  let state: CheckState
  let isMake: Bool
}

enum LabelEdit: Equatable {
  case set(rows: [Thought], add: [String], remove: [String])
  case rename(from: String, to: String)
  case delete(String)
}

@MainActor
@Observable
final class LabelPickerModel {
  enum Target {
    case input
    case rows([Thought])
    case edit
  }

  let target: Target
  var query = "" {
    didSet {
      guard query != oldValue else { return }
      followsHighlight = true
      storedHighlight = 0
    }
  }
  @ObservationIgnored private(set) var followsHighlight = true
  private var storedHighlight = 0
  var highlight: Int {
    get { min(storedHighlight, max(items.count - 1, 0)) }
    set {
      followsHighlight = true
      storedHighlight = newValue
    }
  }

  @ObservationIgnored private let strip: LabelStripModel
  @ObservationIgnored private let current: () -> [[String]]
  @ObservationIgnored private let write: ([String]) -> Void

  init(
    target: Target, strip: LabelStripModel, current: @escaping () -> [[String]],
    write: @escaping ([String]) -> Void = { _ in }
  ) {
    self.target = target
    self.strip = strip
    self.current = current
    self.write = write
  }

  var isRows: Bool {
    if case .rows = target { true } else { false }
  }

  var isEdit: Bool {
    if case .edit = target { true } else { false }
  }

  var problem: LabelProblem? {
    query.isEmpty ? nil : LabelRules.problem(with: query)
  }

  private var makeName: String? {
    guard !query.isEmpty, LabelRules.problem(with: query) == nil else { return nil }
    let wanted = LabelRules.key(query)
    return strip.names.contains { LabelRules.key($0) == wanted } ? nil : query
  }

  var items: [PickerItem] {
    let held = current().map { Set($0.map(LabelRules.key)) }
    let shown = LabelRules.ranked(strip.names, matching: query, includingSubstrings: true)
    var result = shown.map { name in
      let key = LabelRules.key(name)
      let having = held.filter { $0.contains(key) }.count
      let state: CheckState =
        having == 0 ? .off : (having == held.count ? .on : .mixed)
      return PickerItem(name: name, state: state, isMake: false)
    }
    if let make = makeName { result.append(PickerItem(name: make, state: .off, isMake: true)) }
    return result
  }

  func point(at row: Int) {
    followsHighlight = false
    storedHighlight = row
  }

  func moveHighlight(_ delta: Int) {
    let last = items.count - 1
    guard last >= 0 else { return }
    highlight = min(max(highlight + delta, 0), last)
  }

  func toggle() -> LabelEdit? {
    let shown = items
    guard shown.indices.contains(highlight) else { return nil }
    let item = shown[highlight]
    if item.isMake {
      strip.add(item.name)
      query = ""
      storedHighlight = items.firstIndex { $0.name == item.name } ?? 0
    }
    let removing = item.state == .on
    let add = removing ? [] : [item.name]
    let remove = removing ? [item.name] : []
    switch target {
    case .rows(let rows):
      return .set(rows: rows, add: add, remove: remove)
    case .input, .edit:
      write(Self.retagged(current().first ?? [], add: add, remove: remove))
      return .set(rows: [], add: add, remove: remove)
    }
  }

  nonisolated static func renamed(_ tags: [String], from: String, to: String) -> [String] {
    let wanted = LabelRules.key(from)
    return LabelRules.unique(tags.map { LabelRules.key($0) == wanted ? to : $0 })
  }

  nonisolated static func deleted(_ tags: [String], name: String) -> [String] {
    let dropped = LabelRules.key(name)
    return tags.filter { LabelRules.key($0) != dropped }
  }

  nonisolated static func retagged(_ tags: [String], add: [String], remove: [String]) -> [String] {
    let dropped = Set(remove.map(LabelRules.key))
    var result = tags.filter { !dropped.contains(LabelRules.key($0)) }
    for name in add where !result.contains(where: { LabelRules.key($0) == LabelRules.key(name) }) {
      result.append(name)
    }
    return result
  }
}

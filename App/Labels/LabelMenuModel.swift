import Foundation
import Observation
import ThoughtsCore

struct LabelMenuItem: Equatable {
  let name: String
  let count: Int
  let isSelected: Bool
}

@MainActor
@Observable
final class LabelMenuModel {
  var query = "" {
    didSet { if query != oldValue { storedHighlight = 0 } }
  }
  private var storedHighlight = 0
  var highlight: Int {
    get { min(storedHighlight, max(items.count - 1, 0)) }
    set { storedHighlight = newValue }
  }

  @ObservationIgnored private let strip: LabelStripModel
  @ObservationIgnored private let count: (String) -> Int

  init(strip: LabelStripModel, count: @escaping (String) -> Int) {
    self.strip = strip
    self.count = count
  }

  var items: [LabelMenuItem] {
    LabelRules.ranked(strip.shownNames, matching: query, includingSubstrings: true).map {
      LabelMenuItem(name: $0, count: count($0), isSelected: strip.activeNames.contains($0))
    }
  }

  var highlightedName: String? {
    let shown = items
    return shown.indices.contains(highlight) ? shown[highlight].name : nil
  }

  func moveHighlight(_ delta: Int) {
    let last = items.count - 1
    guard last >= 0 else { return }
    highlight = min(max(highlight + delta, 0), last)
  }

  func pick(_ name: String, additive: Bool) -> Bool {
    if additive {
      strip.toggle(name)
      return false
    }
    strip.select(name)
    return true
  }
}

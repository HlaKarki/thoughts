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

  func keepHighlight(on name: String) {
    guard let index = items.firstIndex(where: { $0.name == name }) else { return }
    storedHighlight = index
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
}

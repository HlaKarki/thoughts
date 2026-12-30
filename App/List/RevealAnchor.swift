import SwiftUI

extension UnitPoint {
  static func revealing(
    _ row: CGRect, in viewport: CGFloat, clearingTop top: CGFloat, bottom: CGFloat
  ) -> UnitPoint? {
    let lowest = viewport - bottom - row.height
    let origin: CGFloat
    if row.minY < top || lowest < top {
      origin = top
    } else if row.minY > lowest {
      origin = lowest
    } else {
      return nil
    }
    let travel = viewport - row.height
    return UnitPoint(x: 0.5, y: travel > 0 ? origin / travel : 0)
  }
}

struct RowFilter: Equatable {
  var labels: [String] = []
  var search = ""
}

final class KeptRow {
  struct Key: Equatable {
    let name: String
    let filter: RowFilter
    let editingHeight: CGFloat?
  }

  private var seen: Key?

  func forget() {
    seen = nil
  }

  func isDue(_ key: Key, followsCursor: Bool) -> Bool {
    defer { seen = key }
    if let seen, seen.filter != key.filter { return true }
    if let height = key.editingHeight {
      return key.name != seen?.name || height != seen?.editingHeight
    }
    return key.name != seen?.name && followsCursor
  }
}

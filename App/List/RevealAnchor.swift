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
    return UnitPoint(x: 0.5, y: travel == 0 ? 0 : origin / travel)
  }
}

struct RowFilter: Equatable {
  var labelChanges = 0
  var search = ""
}

final class KeptRow {
  struct Key: Equatable {
    let name: String
    let filter: RowFilter
    let editingHeight: CGFloat?
  }

  enum Change {
    case arrived
    case grew
  }

  private var seen: Key?

  func forget() {
    seen = nil
  }

  func change(to key: Key, followsCursor: Bool) -> Change? {
    defer { seen = key }
    if let seen, seen.filter != key.filter { return .arrived }
    if let height = key.editingHeight {
      guard key.name == seen?.name, let before = seen?.editingHeight else { return .arrived }
      return height == before ? nil : .grew
    }
    return key.name != seen?.name && followsCursor ? .arrived : nil
  }
}

import SwiftUI
import Testing

@testable import Thoughts

struct TagLineTests {
  @Test func fitsTagsThenPlus() {
    let plus: (Int) -> CGFloat = { _ in 20 }
    #expect(
      TagLineLayout.shownCount(widths: [40, 40, 40], available: 200, gap: 4, plusWidth: plus) == 3)
    #expect(
      TagLineLayout.shownCount(widths: [60, 60, 60, 60], available: 200, gap: 4, plusWidth: plus)
        == 2)
    #expect(
      TagLineLayout.shownCount(widths: [300, 60], available: 200, gap: 4, plusWidth: plus) == 0)
    #expect(TagLineLayout.shownCount(widths: [], available: 200, gap: 4, plusWidth: plus) == 0)
  }
}

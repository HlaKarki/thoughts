import SwiftUI
import Testing
import ThoughtsCore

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

@MainActor
@Suite(.throwaway)
struct RowAccessibilityTests {
  @Test func accessibilityLabelNamesShownLabels() throws {
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    let thought = try fixture.addText("Pay rent", daysAgo: 1, tags: ["Home", "bills", "Work"])
    let row = ThoughtRow(
      thought: thought, time: "Mon", selected: false, hiddenLabels: ["work"])
    #expect(row.spokenLabel == "Pay rent, Mon, Labels: Home, bills")
    let bare = ThoughtRow(
      thought: thought, time: "Mon", selected: false, hiddenLabels: ["home", "bills", "work"])
    #expect(bare.spokenLabel == "Pay rent, Mon")
  }
}

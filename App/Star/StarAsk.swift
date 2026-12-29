import Foundation

struct StarAsk {
  static let thoughtsNeeded = 20
  static let daysNeeded = 7
  static let openingsAllowed = 3
  static let page = URL(string: "https://github.com/HlaKarki/thoughts")!

  let thoughts: Int
  let oldest: Date?
  let openings: Int
  let answered: Bool

  func isDue(at now: Date) -> Bool {
    guard !answered, openings < Self.openingsAllowed, thoughts >= Self.thoughtsNeeded, let oldest
    else { return false }
    return now.timeIntervalSince(oldest) >= Double(Self.daysNeeded) * 86400
  }
}

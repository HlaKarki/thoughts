import ArgumentParser
import Foundation
import ThoughtsCore

struct PageRequest {
  static let mcpLimits = 1...100
  static let mcpDefault = 25

  var limit: Int?
  var cursor: String?
  var since: Date?
  var before: Date?
}

struct ThoughtPage {
  let thoughts: [Thought]
  let total: Int
  let nextCursor: String?
  let unreadable: [String]

  init(_ entries: [ThoughtEntry], request: PageRequest, where keep: (Thought) -> Bool) throws {
    var kept: [Thought] = []
    var unreadable: [String] = []
    for entry in entries {
      switch entry {
      case .malformed(let file, _): unreadable.append(file.path)
      case .thought(let thought):
        if let since = request.since, thought.created < since { continue }
        if let before = request.before, thought.created >= before { continue }
        if keep(thought) { kept.append(thought) }
      }
    }
    let newestFirst = kept.sorted { Place($1) < Place($0) }
    let after = try request.cursor.map(Place.init(cursor:))
    let rest = newestFirst.drop { thought in after.map { !(Place(thought) < $0) } ?? false }
    let page = rest.prefix(request.limit ?? rest.count)
    thoughts = Array(page)
    total = kept.count
    nextCursor = page.count < rest.count ? page.last.map { Place($0).cursor } : nil
    self.unreadable = unreadable.sorted()
  }
}

private struct Place: Comparable {
  let created: Double
  let file: String

  init(_ thought: Thought) {
    created = thought.created.timeIntervalSinceReferenceDate
    file = thought.file.lastPathComponent
  }

  init(cursor: String) throws {
    guard let data = Data(base64Encoded: cursor) else { throw Self.invalid }
    let parts = String(decoding: data, as: UTF8.self)
      .split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2, let bits = UInt64(parts[0], radix: 36), !parts[1].isEmpty else {
      throw Self.invalid
    }
    created = Double(bitPattern: bits)
    file = String(parts[1])
  }

  var cursor: String {
    Data((String(created.bitPattern, radix: 36) + "|" + file).utf8).base64EncodedString()
  }

  static func < (lhs: Place, rhs: Place) -> Bool {
    lhs.created == rhs.created ? lhs.file < rhs.file : lhs.created < rhs.created
  }

  private static let invalid = ValidationError("cursor is not one this server returned")
}

enum DateArgument {
  static func parse(_ text: String, named name: String) throws -> Date {
    let formatter = ISO8601DateFormatter()
    for options: ISO8601DateFormatter.Options in [
      [.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds],
    ] {
      formatter.formatOptions = options
      if let date = formatter.date(from: text) { return date }
    }
    formatter.formatOptions = [.withFullDate]
    formatter.timeZone = .current
    if text.count == 10, let date = formatter.date(from: text) { return date }
    throw ValidationError("\(name) must be a date like 2026-11-29 or 2026-11-29T09:30:00Z")
  }
}

struct PageOptions: ParsableArguments {
  @Option(help: "Show only the newest of them, up to this many.") var limit: Int?
  @Option(help: "Show those added on or after this date, like 2026-11-29.") var since: String?
  @Option(help: "Show those added before this date, like 2026-11-29.") var before: String?

  func validate() throws {
    if let limit, limit < 1 { throw ValidationError("--limit must be 1 or more") }
    _ = try request()
  }

  func request() throws -> PageRequest {
    PageRequest(
      limit: limit,
      since: try since.map { try DateArgument.parse($0, named: "--since") },
      before: try before.map { try DateArgument.parse($0, named: "--before") })
  }
}

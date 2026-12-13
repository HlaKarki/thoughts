import Foundation

public struct SearchQuery: Sendable, Equatable {
  public struct Term: Sendable, Equatable {
    public let text: String
    public let isPhrase: Bool
  }

  public private(set) var terms: [Term] = []
  public private(set) var filters = SearchFilters()

  public init(_ query: String) {
    var rest = query[...]
    while let start = rest.firstIndex(where: { !$0.isWhitespace }) {
      rest = rest[start...]
      if rest.first == "\"" {
        let (text, closed) = Self.takeQuoted(&rest)
        add(text, isPhrase: closed)
      } else if let app = Self.takeValue("app:", &rest) {
        filters.apps.append(app)
      } else if let label = Self.takeValue("label:", &rest) {
        filters.labels.append(label)
      } else {
        let end = rest.firstIndex(where: \.isWhitespace) ?? rest.endIndex
        let word = String(rest[..<end])
        rest = rest[end...]
        if let state = SearchFilters.State(token: word) {
          filters.states.append(state)
        } else {
          add(word, isPhrase: false)
        }
      }
    }
  }

  public var isEmpty: Bool { terms.isEmpty && filters.isEmpty }

  var pattern: String? {
    guard !terms.isEmpty else { return nil }
    return terms.map { term in
      let quoted = "\"" + term.text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
      return term.isPhrase ? quoted : quoted + "*"
    }
    .joined(separator: " AND ")
  }

  private mutating func add(_ text: String, isPhrase: Bool) {
    guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return }
    terms.append(Term(text: text, isPhrase: isPhrase))
  }

  private static func takeQuoted(_ rest: inout Substring) -> (text: String, closed: Bool) {
    rest.removeFirst()
    let end = rest.firstIndex(of: "\"")
    let text = String(rest[..<(end ?? rest.endIndex)])
    rest = end.map { rest[rest.index(after: $0)...] } ?? rest[rest.endIndex...]
    return (text.trimmingCharacters(in: .whitespacesAndNewlines), end != nil)
  }

  private static func takeValue(_ key: String, _ rest: inout Substring) -> String? {
    guard let prefix = rest.range(of: key, options: [.anchored, .caseInsensitive]) else {
      return nil
    }
    var after = rest[prefix.upperBound...]
    let name: String
    if after.first == "\"" {
      name = takeQuoted(&after).text
    } else {
      let end = after.firstIndex(where: \.isWhitespace) ?? after.endIndex
      name = String(after[..<end])
      after = after[end...]
    }
    guard !name.isEmpty else { return nil }
    rest = after
    return name
  }
}

public struct SearchFilters: Sendable, Equatable {
  public enum State: String, Sendable, Equatable {
    case done, open, cleared, image

    init?(token: String) {
      let lowered = token.lowercased()
      guard lowered.hasPrefix("is:") else { return nil }
      self.init(rawValue: String(lowered.dropFirst(3)))
    }
  }

  public internal(set) var states: [State] = []
  public internal(set) var apps: [String] = []
  public internal(set) var labels: [String] = []

  public var isEmpty: Bool { states.isEmpty && apps.isEmpty && labels.isEmpty }

  public func match(_ thought: Thought) -> Bool {
    states.allSatisfy { state in
      switch state {
      case .done: thought.done != nil && !thought.cleared
      case .open: thought.done == nil
      case .cleared: thought.cleared
      case .image: if case .image = thought.content { true } else { false }
      }
    }
      && apps.allSatisfy { app in
        thought.source?.app?.range(
          of: app, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
      }
      && (labels.isEmpty
        || labels.contains { label in
          thought.tags.contains { LabelRules.key($0) == LabelRules.key(label) }
        })
  }
}

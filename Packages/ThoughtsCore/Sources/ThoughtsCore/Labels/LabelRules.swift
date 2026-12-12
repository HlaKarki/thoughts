import Foundation

public enum LabelProblem: Equatable, Sendable {
  case empty
  case whitespace
  case comma
  case slash
  case leadingHash
  case digitsOnly
  case tooLong

  public var message: String {
    switch self {
    case .empty: "Label names can't be empty"
    case .whitespace: "Label names can't have spaces"
    case .comma: "Label names can't have commas"
    case .slash: "Label names can't have /"
    case .leadingHash: "Label names can't start with #"
    case .digitsOnly: "Label names can't be only numbers"
    case .tooLong: "Label names can be at most \(LabelRules.maxLength) characters"
    }
  }
}

public enum LabelRules {
  public static let maxLength = 40

  public static func key(_ name: String) -> String {
    name.folding(options: [.caseInsensitive], locale: nil)
  }

  public static func problem(with name: String) -> LabelProblem? {
    if name.isEmpty { return .empty }
    if name.contains(where: \.isWhitespace) { return .whitespace }
    if name.contains(",") { return .comma }
    if name.contains("/") { return .slash }
    if name.hasPrefix("#") { return .leadingHash }
    if name.allSatisfy(\.isASCII) && name.allSatisfy(\.isNumber) { return .digitsOnly }
    if name.count > maxLength { return .tooLong }
    return nil
  }

  public static func canonical(_ name: String, among known: [String]) -> String {
    let wanted = key(name)
    return known.first { key($0) == wanted } ?? name
  }

  public static func ranked(
    _ names: [String], matching query: String, includingSubstrings: Bool
  ) -> [String] {
    let wanted = key(query)
    guard !wanted.isEmpty else { return names }
    var exact: [String] = []
    var prefix: [String] = []
    var inside: [String] = []
    for name in names {
      let folded = key(name)
      if folded == wanted {
        exact.append(name)
      } else if folded.hasPrefix(wanted) {
        prefix.append(name)
      } else if includingSubstrings, folded.contains(wanted) {
        inside.append(name)
      }
    }
    return exact + prefix + inside
  }

  public static func unique(_ names: [String]) -> [String] {
    var seen: Set<String> = []
    return names.filter { seen.insert(key($0)).inserted }
  }
}

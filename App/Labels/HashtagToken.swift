import ThoughtsCore

struct HashtagMatch: Equatable {
  let range: Range<String.Index>
  let prefix: String
  let names: [String]
}

enum HashtagToken {
  static func searchPrefix(in query: String, names: [String]) -> (prefix: String, rest: String)? {
    let words = query.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    for (position, word) in words.enumerated() where word.hasPrefix("#") && word.count > 1 {
      let prefix = String(word.dropFirst())
      guard matching(prefix, in: names).isEmpty == false else { continue }
      var others = words
      others.remove(at: position)
      return (prefix, others.joined(separator: " "))
    }
    return nil
  }

  static func matching(_ prefix: String, in names: [String]) -> [String] {
    let wanted = LabelRules.key(prefix)
    return names.filter { LabelRules.key($0).hasPrefix(wanted) }
  }

  static func ranked(_ prefix: String, in names: [String]) -> [String] {
    LabelRules.ranked(names, matching: prefix, includingSubstrings: false)
  }

  static func at(text: String, caret: Int, names: [String]) -> HashtagMatch? {
    let caretIndex = text.index(text.startIndex, offsetBy: min(max(caret, 0), text.count))
    var start = caretIndex
    while start > text.startIndex {
      let before = text.index(before: start)
      if text[before].isWhitespace { break }
      start = before
    }
    guard start < caretIndex, text[start] == "#" else { return nil }
    let prefix = String(text[text.index(after: start)..<caretIndex])
    guard !prefix.isEmpty, !prefix.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
    var end = caretIndex
    while end < text.endIndex, !text[end].isWhitespace { end = text.index(after: end) }
    let found = ranked(prefix, in: names)
    guard !found.isEmpty else { return nil }
    return HashtagMatch(range: start..<end, prefix: prefix, names: found)
  }
}

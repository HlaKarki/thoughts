import ThoughtsCore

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
}

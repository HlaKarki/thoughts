import Foundation

public struct LabelCatalog: Sendable {
  private let location: StorageLocation

  public init(location: StorageLocation) {
    self.location = location
  }

  public func order(for folder: URL) throws -> [String] {
    let labels = try location.readSettings()["labels"] as? [String: Any]
    return labels?[Self.key(for: folder)] as? [String] ?? []
  }

  public func setOrder(_ names: [String], for folder: URL) throws {
    let key = Self.key(for: folder)
    try location.updateSettings { settings in
      var labels = settings["labels"] as? [String: Any] ?? [:]
      labels[key] = names
      settings["labels"] = labels
    }
  }

  public static func strip(saved: [String], found: [[String]]) -> [String] {
    var seen = Set(saved.map(LabelRules.key))
    var added: [String] = []
    for name in found.joined() where seen.insert(LabelRules.key(name)).inserted {
      added.append(name)
    }
    added.sort { $0.localizedStandardCompare($1) == .orderedAscending }
    return saved + added
  }

  private static func key(for folder: URL) -> String {
    folder.standardizedFileURL.path
  }
}

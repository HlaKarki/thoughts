import Foundation
import Testing

@testable import ThoughtsCore

private func temporaryHome() -> URL {
  let home = FileManager.default.temporaryDirectory
    .appendingPathComponent("label-catalog-tests-\(UUID().uuidString)")
  try! FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
  return home
}

@Test func stripKeepsSavedOrderThenSortsNewNames() {
  #expect(
    LabelCatalog.strip(saved: ["work", "agent"], found: [["home", "agent"], ["Ideas"]])
      == ["work", "agent", "home", "Ideas"])
  #expect(LabelCatalog.strip(saved: ["Agent"], found: [["agent"]]) == ["Agent"])
}

@Test func stripKeepsSavedNamesNoThoughtCarries() {
  #expect(LabelCatalog.strip(saved: ["old"], found: []) == ["old"])
}

@Test func stripDedupesNewNamesByKeyWithFirstCasing() {
  #expect(
    LabelCatalog.strip(saved: [], found: [["Beta", "alpha"], ["beta", "ALPHA"]]) == [
      "alpha", "Beta",
    ])
}

@Test func orderIsPerFolderAndKeepsOtherKeys() throws {
  let home = temporaryHome()
  defer { try? FileManager.default.removeItem(at: home) }
  let location = StorageLocation(environment: [:], home: home)
  let a = home.appendingPathComponent("a")
  let b = home.appendingPathComponent("b")
  try location.setFolder(a)
  let catalog = LabelCatalog(location: location)
  try catalog.setOrder(["x"], for: a)
  try catalog.setOrder(["y"], for: b)
  #expect(try catalog.order(for: a) == ["x"])
  #expect(try catalog.order(for: b) == ["y"])
  #expect(try location.configuredFolder() == a)
}

@Test func orderIsEmptyWhenNothingIsSaved() throws {
  let home = temporaryHome()
  defer { try? FileManager.default.removeItem(at: home) }
  let location = StorageLocation(environment: [:], home: home)
  let catalog = LabelCatalog(location: location)
  let a = home.appendingPathComponent("a")
  #expect(try catalog.order(for: a) == [])
  try location.setFolder(a)
  #expect(try catalog.order(for: a) == [])
  try catalog.setOrder(["x"], for: a)
  #expect(try catalog.order(for: home.appendingPathComponent("b")) == [])
}

@Test func orderIsEmptyWhenTheEntryIsNotAListOfStrings() throws {
  let home = temporaryHome()
  defer { try? FileManager.default.removeItem(at: home) }
  let location = StorageLocation(environment: [:], home: home)
  let a = home.appendingPathComponent("a")
  try FileManager.default.createDirectory(
    at: location.supportFolder, withIntermediateDirectories: true)
  let json = "{\"labels\":{\"\(a.standardizedFileURL.path)\":[1,2]}}"
  try json.write(to: location.settingsFile, atomically: true, encoding: .utf8)
  #expect(try LabelCatalog(location: location).order(for: a) == [])
}

@Test func moveCarriesLabelOrder() throws {
  let home = temporaryHome()
  defer { try? FileManager.default.removeItem(at: home) }
  let location = StorageLocation(environment: [:], home: home)
  let a = home.appendingPathComponent("a")
  let b = home.appendingPathComponent("b")
  try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
  try location.setFolder(a)
  let catalog = LabelCatalog(location: location)
  try catalog.setOrder(["x", "y"], for: a)
  try location.move(to: b)
  #expect(try catalog.order(for: b) == ["x", "y"])
  #expect(try catalog.order(for: a) == [])
}

@Test func moveWithoutAnEntryWritesNoLabelsKey() throws {
  let home = temporaryHome()
  defer { try? FileManager.default.removeItem(at: home) }
  let location = StorageLocation(environment: [:], home: home)
  let a = home.appendingPathComponent("a")
  try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
  try location.setFolder(a)
  try location.move(to: home.appendingPathComponent("b"))
  let data = try Data(contentsOf: location.settingsFile)
  let settings = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  #expect(settings["labels"] == nil)
}

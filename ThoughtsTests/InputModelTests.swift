import AppKit
import Foundation
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct InputModelTests {
  final class Flag: @unchecked Sendable {
    var on = false
  }

  final class Saves {
    var all: [ManualSave] = []
    var failures: [String] = []
  }

  static func rig() throws -> (fixture: ListFixture, saves: Saves, board: NSPasteboard) {
    let fixture = try ListFixture()
    let saves = Saves()
    fixture.input.onManualSave = { saves.all.append($0) }
    let board = Throwaway.pasteboard()
    return (fixture, saves, board)
  }

  @Test func enterAddsTheTrimmedTextAndAnEmptyInputDoesNothing() async throws {
    let (fixture, saves, _) = try Self.rig()
    fixture.input.text = "   \n "
    await fixture.input.submit()
    #expect(try fixture.store.entries().isEmpty)
    #expect(saves.all.isEmpty)
    fixture.input.text = "  Ask the team for the staging API key \n"
    await fixture.input.submit()
    let stored = try fixture.store.entries().compactMap(\.thought)
    #expect(stored.count == 1)
    #expect(stored.first?.content == .text("Ask the team for the staging API key"))
    #expect(fixture.input.text.isEmpty)
    #expect(saves.all.map(\.file) == stored.map(\.file))
  }

  @Test func pastedImageAttachesAndTheTextBecomesItsNote() async throws {
    let (fixture, saves, board) = try Self.rig()
    board.clearContents()
    board.setData(try ListFixture.png(), forType: .png)
    fixture.input.paste(board)
    #expect(fixture.input.attachment != nil)
    #expect(fixture.input.text.isEmpty)
    fixture.input.text = " Toast overlaps the header "
    await fixture.input.submit()
    #expect(fixture.input.attachment == nil)
    let stored = try fixture.store.entries().compactMap(\.thought)
    guard case .image(let name, let note) = stored.first?.content else {
      Issue.record("expected a screenshot")
      return
    }
    #expect(note == "Toast overlaps the header")
    #expect(name.hasSuffix(".png"))
    #expect(saves.all.first?.pasteboardChangeCount == board.changeCount)
  }

  @Test func imageOnlyAttachmentAddsWithAnEmptyNote() async throws {
    let (fixture, _, board) = try Self.rig()
    board.clearContents()
    board.setData(try ListFixture.png(), forType: .png)
    fixture.input.paste(board)
    await fixture.input.submit()
    let stored = try fixture.store.entries().compactMap(\.thought)
    guard case .image(_, let note) = stored.first?.content else {
      Issue.record("expected a screenshot")
      return
    }
    #expect(note.isEmpty)
  }

  @Test func pastedTextGoesIntoTheFieldAndRemoveClearsTheImage() throws {
    let (fixture, _, board) = try Self.rig()
    board.clearContents()
    board.setString("a copied line", forType: .string)
    fixture.input.paste(board)
    #expect(fixture.input.text == "a copied line")
    #expect(fixture.input.attachment == nil)
    board.clearContents()
    board.setData(try ListFixture.png(), forType: .png)
    #expect(fixture.input.takeImage(from: board))
    fixture.input.removeAttachment()
    #expect(fixture.input.attachment == nil)
  }

  @Test func droppedFilesAndTextAreAddedAtOnce() async throws {
    let (fixture, saves, board) = try Self.rig()
    board.clearContents()
    board.setString("dropped words", forType: .string)
    #expect(fixture.input.drop(board))
    await ListFixture.settle()
    let stored = try fixture.store.entries().compactMap(\.thought)
    #expect(stored.map(\.content) == [.text("dropped words")])
    #expect(saves.all.count == 1)
    #expect(saves.all.first?.pasteboardChangeCount == nil)
    board.clearContents()
    #expect(!fixture.input.drop(board))
  }

  @Test func aDroppedFileReportsItsSourceFileInTheManualSave() async throws {
    let (fixture, saves, board) = try Self.rig()
    let folder = TempFolder()
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    let file = folder.url.appendingPathComponent("capture.png")
    try ListFixture.png().write(to: file)
    board.clearContents()
    board.writeObjects([file as NSURL])
    #expect(fixture.input.drop(board))
    await ListFixture.settle()
    let save = try #require(saves.all.first)
    #expect(save.sourceFile?.path == file.path)
    #expect(save.file.pathExtension == "md")
  }

  static func fill(_ board: NSPasteboard, file: URL? = nil, text: String? = nil, image: Bool) throws
  {
    board.clearContents()
    if let file { board.writeObjects([file as NSURL]) }
    if let text {
      board.addTypes([.string], owner: nil)
      board.setString(text, forType: .string)
    }
    if image {
      let tiff = try #require(NSImage(data: try ListFixture.png())?.tiffRepresentation)
      board.addTypes([.tiff], owner: nil)
      board.setData(tiff, forType: .tiff)
    }
  }

  @Test func anImageFileCopiedInFinderAttachesThatFileNotItsIcon() async throws {
    let (fixture, _, board) = try Self.rig()
    let folder = TempFolder()
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    let file = folder.url.appendingPathComponent("capture.png")
    try ListFixture.png().write(to: file)
    try Self.fill(board, file: file, image: true)
    fixture.input.paste(board)
    await fixture.input.pasteRead?.value
    guard case .image(.file(let attached), _) = fixture.input.attachment else {
      Issue.record("expected the image file")
      return
    }
    #expect(attached.lastPathComponent == "capture.png")
  }

  @Test func aNonImageFileCopiedInFinderAttachesNothingFromItsIcon() throws {
    let (fixture, _, board) = try Self.rig()
    let folder = TempFolder()
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    let file = folder.url.appendingPathComponent("report.pdf")
    try Data("%PDF-1.4".utf8).write(to: file)
    try Self.fill(board, file: file, image: true)
    #expect(!fixture.input.takeImage(from: board))
    fixture.input.paste(board)
    #expect(fixture.input.attachment == nil)
  }

  @Test func copiedCellTextGoesIntoTheFieldEvenWithAPictureBesideIt() throws {
    let (fixture, _, board) = try Self.rig()
    try Self.fill(board, text: "Q3\t4200", image: true)
    #expect(!fixture.input.takeImage(from: board))
    fixture.input.paste(board)
    #expect(fixture.input.text == "Q3\t4200")
    #expect(fixture.input.attachment == nil)
  }

  @Test func aBrowserCopyImageAttachesThePictureNotItsAddress() throws {
    let (fixture, _, board) = try Self.rig()
    try Self.fill(board, text: "https://example.com/cat.png", image: true)
    fixture.input.paste(board)
    #expect(fixture.input.attachment != nil)
    #expect(fixture.input.text.isEmpty)
  }

  @Test func aCopiedLinkWithNoPictureIsText() throws {
    let (fixture, _, board) = try Self.rig()
    try Self.fill(board, text: "https://example.com/cat.png", image: false)
    fixture.input.paste(board)
    #expect(fixture.input.text == "https://example.com/cat.png")
    #expect(fixture.input.attachment == nil)
  }

  @Test func pictureDataWithNoTextAttaches() throws {
    let (fixture, _, board) = try Self.rig()
    try Self.fill(board, image: true)
    fixture.input.paste(board)
    #expect(fixture.input.attachment != nil)
    #expect(fixture.input.text.isEmpty)
  }

  @Test func hashtagIgnoresMidWordAndDigits() {
    #expect(HashtagToken.at(text: "issue #42", caret: 9, names: ["agent"]) == nil)
    #expect(HashtagToken.at(text: "C#", caret: 2, names: ["c"]) == nil)
    #expect(HashtagToken.at(text: "Cap #", caret: 5, names: ["agent"]) == nil)
    #expect(HashtagToken.at(text: "Cap #zz", caret: 7, names: ["agent"]) == nil)
    let match = HashtagToken.at(text: "Cap #ag", caret: 7, names: ["agent", "work"])
    #expect(match?.names == ["agent"])
    #expect(match?.prefix == "ag")
  }

  static func labelled(_ names: [String]) throws -> (ListFixture, Saves) {
    let (fixture, saves, _) = try rig()
    for name in names { fixture.model.strip.add(name) }
    return (fixture, saves)
  }

  @Test func tabPicksAndReturnSavesAsTyped() async throws {
    let (fixture, _) = try Self.labelled(["agent", "work"])
    fixture.model.strip.select("work")
    #expect(fixture.input.picked == ["work"])
    fixture.input.text = "Cap #ag"
    fixture.input.caret = 7
    #expect(fixture.input.suggestion?.names == ["agent"])
    await fixture.input.submit()
    let saved = try #require(try fixture.store.entries().compactMap(\.thought).first)
    #expect(saved.content == .text("Cap #ag"))
    #expect(saved.tags == ["work"])
    fixture.input.text = "Cap #ag"
    fixture.input.caret = 7
    fixture.input.pickSuggestion(0)
    #expect(fixture.input.text == "Cap")
    #expect(fixture.input.picked == ["work", "agent"])
    fixture.input.text = "Cap #AG"
    fixture.input.caret = 7
    fixture.input.pickSuggestion(0)
    #expect(fixture.input.picked == ["work", "agent"])
  }

  @Test func theMakeRowAddsAValidNewLabel() throws {
    let (fixture, _) = try Self.labelled(["agent"])
    fixture.input.text = "Cap #age"
    fixture.input.caret = 8
    #expect(fixture.input.makeName == "age")
    fixture.input.pickSuggestion(1)
    #expect(fixture.model.strip.names == ["agent", "age"])
    #expect(fixture.input.picked == ["age"])
    #expect(fixture.input.text == "Cap")
    fixture.input.text = "Cap #agent"
    fixture.input.caret = 10
    #expect(fixture.input.makeName == nil)
  }

  @Test func closingTheSuggestionKeepsTheTextAndReopensOnNextTyping() throws {
    let (fixture, _) = try Self.labelled(["agent"])
    fixture.input.text = "Cap #ag"
    fixture.input.caret = 7
    fixture.input.closeSuggestion()
    #expect(fixture.input.suggestion == nil)
    #expect(fixture.input.text == "Cap #ag")
    fixture.input.text = "Cap #age"
    fixture.input.caret = 8
    #expect(fixture.input.suggestion != nil)
  }

  @Test func savesResetPickedToStripDefault() async throws {
    let (fixture, _) = try Self.labelled(["agent", "work"])
    fixture.model.strip.select("agent")
    fixture.input.unpick("agent")
    fixture.input.pick("work")
    fixture.input.text = "x"
    await fixture.input.submit()
    let saved = try #require(try fixture.store.entries().compactMap(\.thought).first)
    #expect(saved.tags == ["work"])
    #expect(fixture.input.picked == ["agent"])
    fixture.model.strip.select("work")
    #expect(fixture.input.picked == ["work"])
    fixture.model.strip.toggle("agent")
    #expect(fixture.input.picked == [])
  }

  @Test func dropAndPasteCarryPicked() async throws {
    let (fixture, saves, board) = try Self.rig()
    fixture.model.strip.add("agent")
    fixture.model.strip.select("agent")
    board.clearContents()
    board.setString("dropped words", forType: .string)
    #expect(fixture.input.drop(board))
    await ListFixture.settle()
    #expect(try fixture.store.entries().compactMap(\.thought).map(\.tags) == [["agent"]])
    #expect(fixture.input.picked == ["agent"])
    board.clearContents()
    board.setData(try ListFixture.png(), forType: .png)
    fixture.input.paste(board)
    await fixture.input.submit()
    #expect(
      try fixture.store.entries().compactMap(\.thought).map(\.tags) == [["agent"], ["agent"]])
    #expect(saves.all.count == 2)
  }

  @Test func outsideSavesNeverCarryPicked() async throws {
    let (fixture, _, board) = try Self.rig()
    fixture.model.strip.add("agent")
    fixture.model.strip.select("agent")
    board.clearContents()
    board.setString("from the edge", forType: .string)
    #expect(fixture.input.drop(board, carriesPicked: false))
    try await fixture.input.save(NewThought(content: .text("shared")), pasteboardChangeCount: nil)
    await ListFixture.settle()
    let tags = try fixture.store.entries().compactMap(\.thought).map(\.tags)
    #expect(tags == [[], []])
  }

  @Test func closingTheSuggestionIsObserved() throws {
    let (fixture, _) = try Self.labelled(["agent"])
    fixture.input.text = "Cap #ag"
    fixture.input.caret = 7
    #expect(fixture.input.suggestion != nil)
    let fired = Flag()
    withObservationTracking {
      _ = fixture.input.suggestion
    } onChange: {
      fired.on = true
    }
    fixture.input.closeSuggestion()
    #expect(fired.on)
    #expect(fixture.input.suggestion == nil)
  }

  @Test func aClosedPopupReopensAfterASaveAndOnAnotherHashtag() async throws {
    let (fixture, _) = try Self.labelled(["agent", "agency"])
    fixture.input.text = "Cap #ag"
    fixture.input.caret = 7
    fixture.input.closeSuggestion()
    await fixture.input.submit()
    fixture.input.text = "Cap #ag"
    fixture.input.caret = 7
    #expect(fixture.input.suggestion != nil)
    fixture.input.closeSuggestion()
    fixture.input.text = "#ag and #ag"
    fixture.input.caret = 3
    fixture.input.closeSuggestion()
    fixture.input.caret = 11
    #expect(fixture.input.suggestion != nil)
    fixture.input.caret = 3
    #expect(fixture.input.suggestion == nil)
  }

  @Test func highlightStaysOnARowWhenTheMatchShrinks() throws {
    let (fixture, _) = try Self.labelled(["agent", "agency", "home"])
    fixture.input.text = "#ag #ho"
    fixture.input.caret = 3
    fixture.input.moveHighlight(2)
    #expect(fixture.input.highlight == 2)
    fixture.input.caret = 7
    #expect(fixture.input.suggestion?.names == ["home"])
    #expect(fixture.input.highlight <= fixture.input.suggestionRowCount - 1)
    fixture.input.pickSuggestion(fixture.input.highlight)
    #expect(fixture.input.picked == ["home"])
  }
}

import AppKit
import Observation
import ThoughtsCore
import UniformTypeIdentifiers

enum Attachment: Equatable {
  case image(ImageInput, preview: NSImage)

  static func == (lhs: Attachment, rhs: Attachment) -> Bool {
    switch (lhs, rhs) {
    case (.image(let left, let leftPreview), .image(let right, let rightPreview)):
      leftPreview === rightPreview && Self.same(left, right)
    }
  }

  private static func same(_ lhs: ImageInput, _ rhs: ImageInput) -> Bool {
    switch (lhs, rhs) {
    case (.data(let left, let leftType), .data(let right, let rightType)):
      left == right && leftType == rightType
    case (.file(let left), .file(let right)):
      left == right
    default:
      false
    }
  }
}

struct ManualSave: Equatable {
  let file: URL
  let tags: [String]
  let sourceFile: URL?
  let pasteboardChangeCount: Int?
}

@MainActor
@Observable
final class InputModel {
  var text = "" {
    didSet { if text != oldValue { highlight = 0 } }
  }
  var picked: [String] = []
  var caret = 0 {
    didSet { if caret != oldValue { storedHighlight = 0 } }
  }
  private var storedHighlight = 0
  private var closed: (text: String, start: Int)?
  var highlight: Int {
    get { min(storedHighlight, max(suggestionRowCount - 1, 0)) }
    set { storedHighlight = newValue }
  }
  var attachment: Attachment? {
    didSet { composerVersion += 1 }
  }
  var isDropTargeted = false

  @ObservationIgnored private weak var list: ListModel?
  @ObservationIgnored var onManualSave: (ManualSave) -> Void = { _ in }
  @ObservationIgnored var source: @MainActor () async -> Source? = { nil }
  @ObservationIgnored var hooks = FrontReturn.Hooks()
  @ObservationIgnored private let location: StorageLocation
  @ObservationIgnored private let now: () -> Date
  @ObservationIgnored private let onFailure: (String) -> Void
  @ObservationIgnored private var attachmentChangeCount: Int?
  @ObservationIgnored private var ledger = SavedLedger()
  @ObservationIgnored private let readThought: @Sendable (URL) -> Thought?
  @ObservationIgnored private(set) var pasteRead: Task<Void, Never>?
  @ObservationIgnored private var composerVersion = 0
  @ObservationIgnored private let files = BlockingQueue("thoughts.input.files", concurrent: true)

  init(
    location: StorageLocation,
    now: @escaping () -> Date = Date.init,
    readThought: @escaping @Sendable (URL) -> Thought? = InputModel.storedThought,
    onFailure: @escaping (String) -> Void
  ) {
    self.location = location
    self.now = now
    self.readThought = readThought
    self.onFailure = onFailure
  }

  func follow(_ list: ListModel) {
    self.list = list
    list.inputLabels = InputLabels(
      read: { [weak self] in self?.picked ?? [] },
      write: { [weak self] in self?.picked = $0 })
    list.strip.onSelectionChange = { [weak self, weak strip = list.strip] in
      self?.picked = strip?.defaultPicked ?? []
    }
  }

  var suggestion: HashtagMatch? {
    guard let list,
      let match = HashtagToken.at(text: text, caret: caret, names: list.strip.names)
    else { return nil }
    if let closed, closed.text == text,
      closed.start == text.distance(from: text.startIndex, to: match.range.lowerBound)
    {
      return nil
    }
    return match
  }

  var makeName: String? {
    guard let match = suggestion, let list, LabelRules.problem(with: match.prefix) == nil else {
      return nil
    }
    let wanted = LabelRules.key(match.prefix)
    return list.strip.names.contains { LabelRules.key($0) == wanted } ? nil : match.prefix
  }

  var suggestionRowCount: Int {
    (suggestion?.names.count ?? 0) + (makeName == nil ? 0 : 1)
  }

  func thoughtCount(of name: String) -> Int {
    list?.thoughtCount(carrying: name) ?? 0
  }

  func moveHighlight(_ delta: Int) {
    let last = suggestionRowCount - 1
    guard last >= 0 else { return }
    highlight = min(max(highlight + delta, 0), last)
  }

  func closeSuggestion() {
    guard let match = suggestion else { return }
    closed = (text, text.distance(from: text.startIndex, to: match.range.lowerBound))
  }

  func pickSuggestion(_ index: Int) {
    guard let match = suggestion, let list else { return }
    let name: String
    if index < match.names.count {
      name = match.names[index]
    } else if let make = makeName, index == match.names.count {
      list.strip.add(make)
      name = make
    } else {
      return
    }
    text = Self.removing(match.range, from: text)
    pick(name)
  }

  func pick(_ name: String) {
    let known = list?.strip.names ?? []
    let canonical = LabelRules.canonical(name, among: known)
    guard !picked.contains(where: { LabelRules.key($0) == LabelRules.key(canonical) }) else {
      return
    }
    picked.append(canonical)
  }

  func unpick(_ name: String) {
    picked.removeAll { LabelRules.key($0) == LabelRules.key(name) }
  }

  func moveCaret(in string: String, utf16 location: Int) {
    guard location >= 0, location <= string.utf16.count else {
      caret = -1
      return
    }
    caret = string.distance(
      from: string.startIndex, to: String.Index(utf16Offset: location, in: string))
  }

  private static func removing(_ range: Range<String.Index>, from text: String) -> String {
    var lower = range.lowerBound
    var upper = range.upperBound
    if upper < text.endIndex, text[upper] == " " {
      upper = text.index(after: upper)
    } else if upper == text.endIndex, lower > text.startIndex,
      text[text.index(before: lower)] == " "
    {
      lower = text.index(before: lower)
    }
    var result = text
    result.removeSubrange(lower..<upper)
    return result
  }

  private var defaultPicked: [String] { list?.strip.defaultPicked ?? [] }

  func submit() async {
    let note = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let content: NewContent
    if case .image(let input, _) = attachment {
      content = .image(input, note: note)
    } else {
      guard !note.isEmpty else {
        onFailure(String(localized: "Type a thought first"))
        return
      }
      content = .text(note)
    }
    let held = (
      text: text, attachment: attachment, changeCount: attachmentChangeCount, picked: picked
    )
    picked = defaultPicked
    closed = nil
    text = ""
    attachment = nil
    attachmentChangeCount = nil
    let recorded = await source()
    let added = await add(
      NewThought(content: content, source: recorded, tags: held.picked, created: now()),
      pasteboardChangeCount: held.changeCount)
    if !added, text.isEmpty, attachment == nil {
      text = held.text
      attachment = held.attachment
      attachmentChangeCount = held.changeCount
      picked = held.picked
    }
  }

  func paste(_ pasteboard: NSPasteboard) {
    if takeImage(from: pasteboard) { return }
    if let string = pasteboard.string(forType: .string) { text += string }
  }

  @discardableResult
  func takeImage(from pasteboard: NSPasteboard) -> Bool {
    switch PasteboardReader.paste(from: pasteboard) {
    case .image(let input, let preview):
      attachment = .image(input, preview: preview)
      attachmentChangeCount = pasteboard.changeCount
      return true
    case .imageFiles(let found):
      read(found, from: pasteboard)
      return true
    case .text, .nothing:
      return false
    }
  }

  private func read(_ found: [URL], from pasteboard: NSPasteboard) {
    composerVersion += 1
    let version = composerVersion
    let changeCount = pasteboard.changeCount
    let files = files
    let done = hooks.read()
    pasteRead = Task { [weak self] in
      defer { done() }
      let read = await files.run { PasteboardReader.preview(of: found) }
      guard let self, self.composerVersion == version, pasteboard.changeCount == changeCount
      else { return }
      guard let read else {
        self.onFailure(String(localized: "That image file can't be read"))
        return
      }
      self.attachment = .image(.file(read.file), preview: read.preview)
      self.attachmentChangeCount = changeCount
    }
  }

  func removeAttachment() {
    attachment = nil
    attachmentChangeCount = nil
  }

  func drop(_ pasteboard: NSPasteboard, source: Source? = nil, carriesPicked: Bool = true) -> Bool {
    let tags = carriesPicked ? picked : []
    let dropped = DropReader.thoughts(from: pasteboard, source: source, now: now()).map {
      var thought = $0
      thought.tags = tags
      return thought
    }
    guard !dropped.isEmpty else {
      onFailure(String(localized: "Drop text, an image or a file"))
      return false
    }
    if carriesPicked { picked = defaultPicked }
    let needsSource = source == nil
    let done = hooks.read()
    Task {
      defer { done() }
      let recorded = needsSource ? await self.source() : nil
      await add(dropped.map { Self.applying(recorded, to: $0) })
    }
    return true
  }

  private static func applying(_ source: Source?, to thought: NewThought) -> NewThought {
    guard var merged = source else { return thought }
    merged.file = thought.source?.file
    var result = thought
    result.source = merged
    return result
  }

  func add(_ thoughts: [NewThought]) async {
    for thought in thoughts { await add(thought, pasteboardChangeCount: nil) }
  }

  func savedLedger() -> SavedLedger {
    ledger.pruned { FileManager.default.fileExists(atPath: $0.path) }
  }

  func thought(at file: URL) async -> Thought? {
    let readThought = readThought
    return await files.run { readThought(file) }
  }

  nonisolated static func storedThought(at file: URL) -> Thought? {
    let store = ThoughtStore(folder: file.deletingLastPathComponent())
    guard case .thought(let thought)? = try? store.entry(at: file) else { return nil }
    return thought
  }

  @discardableResult
  func save(_ new: NewThought, pasteboardChangeCount: Int?) async throws -> Thought {
    let store = ThoughtStore(folder: try location.resolve())
    let saved = try await files.run { try store.add(new) }
    var text: String?
    if case .text(let value) = new.content { text = value }
    ledger.record(
      SavedEntry(
        file: saved.file, clipboardCounts: pasteboardChangeCount.map { [$0] } ?? [], text: text,
        source: new.source ?? Source()))
    let sourceFile = new.source?.file.map { URL(fileURLWithPath: $0) }
    onManualSave(
      ManualSave(
        file: saved.file, tags: saved.tags, sourceFile: sourceFile,
        pasteboardChangeCount: pasteboardChangeCount))
    return saved
  }

  @discardableResult
  private func add(_ new: NewThought, pasteboardChangeCount: Int?) async -> Bool {
    do {
      try await save(new, pasteboardChangeCount: pasteboardChangeCount)
      return true
    } catch let error as ThoughtsError {
      onFailure(ListModel.message(for: error))
    } catch {
      onFailure(error.localizedDescription)
    }
    return false
  }
}

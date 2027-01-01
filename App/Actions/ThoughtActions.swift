import Foundation
import ThoughtsCore

@MainActor
final class ThoughtActions {
  private static let storeWork = BlockingQueue("thoughts.actions.store")

  let list: ListModel
  private let location: StorageLocation
  private let pasteboard: PasteboardWriter
  private let opener: SourceOpener
  let trash: @Sendable (URL) throws -> URL
  let undoManager: UndoManager
  private let now: () -> Date
  private(set) var pending: Task<Void, Never>?
  private(set) var busy = 0
  var written: [URL: FileVersion] = [:]

  init(
    list: ListModel,
    location: StorageLocation,
    pasteboard: PasteboardWriter,
    opener: SourceOpener = .live,
    trash: @escaping @Sendable (URL) throws -> URL = ThoughtStore.moveToTrash,
    undoManager: UndoManager = UndoManager(),
    now: @escaping () -> Date = Date.init
  ) {
    self.list = list
    self.location = location
    self.pasteboard = pasteboard
    self.opener = opener
    self.trash = trash
    self.undoManager = undoManager
    self.now = now
  }

  func perform(_ command: KeyCommand) {
    switch command {
    case .copy: copy()
    case .cut: cut()
    case .copyPath: copyPath()
    case .toggleDone: toggleDone()
    case .delete: delete()
    case .clearDone: clearDone()
    case .openSource: openSource()
    case .showInFinder: showInFinder()
    case .saveEdit: saveEdit()
    case .pickerPick: if togglePicked() { list.closePicker() }
    case .pickerToggle: togglePicked()
    case .nameSubmit: submitName()
    case .deleteLabel(let name): relabel(.delete(name))
    default: break
    }
  }

  private func selectedThoughts() -> [Thought]? {
    let entries = list.selectedEntries
    guard !entries.isEmpty else {
      list.tell(String(localized: "Select a thought first"))
      return nil
    }
    let thoughts = entries.compactMap(\.thought)
    guard !thoughts.isEmpty else {
      list.tell(String(localized: "That file can't be read"))
      return nil
    }
    return thoughts
  }

  private func copy() {
    guard let thoughts = selectedThoughts() else { return }
    copy(thoughts) { [list] in list.confirm(String(localized: "Copied")) }
  }

  private func cut() {
    guard let thoughts = selectedThoughts() else { return }
    copy(thoughts, linkingFile: false) { [self] in
      trash(thoughts) { count in
        count == 1
          ? String(localized: "Copied and moved to the Trash. Press ⌘Z to put it back.")
          : String(localized: "Copied and moved \(count) to the Trash. Press ⌘Z to undo.")
      }
    }
  }

  private func copy(
    _ thoughts: [Thought], linkingFile: Bool = true,
    then copied: @escaping @MainActor () -> Void
  ) {
    guard let store = makeStore() else { return }
    guard thoughts.count == 1, let only = thoughts.first else {
      pasteboard.write(text: CopyFormat.markdownList(thoughts, store: store))
      copied()
      return
    }
    switch only.content {
    case .text(let text):
      pasteboard.write(text: text)
      copied()
    case .image:
      guard let image = store.imageURL(of: only) else {
        list.tell(String(localized: "That image file isn't there anymore"))
        return
      }
      let claim = pasteboard.claim()
      enqueue { [pasteboard, weak list] in
        switch await pasteboard.write(imageAt: image, claim: claim, linkingFile: linkingFile) {
        case .written:
          copied()
        case .superseded:
          break
        case .missing:
          list?.tell(String(localized: "That image file isn't there anymore"))
        case .unreadable:
          list?.tell(String(localized: "That image file can't be read"))
        }
      }
    }
  }

  private func copyPath() {
    let entries = list.selectedEntries
    guard !entries.isEmpty else {
      list.tell(String(localized: "Select a thought first"))
      return
    }
    guard let store = makeStore() else { return }
    let paths = entries.map { entry in
      switch entry {
      case .thought(let thought): CopyFormat.path(of: thought, store: store).path
      case .malformed(let file, _): file.path
      }
    }
    pasteboard.write(text: paths.joined(separator: "\n"))
    list.confirm(
      paths.count == 1
        ? String(localized: "Copied the path") : String(localized: "Copied the paths"))
  }

  private func toggleDone() {
    guard let thoughts = selectedThoughts() else { return }
    let done = thoughts.contains { !list.isDone($0) }
    let changing = thoughts.filter { list.isDone($0) != done }
    let names = changing.map { $0.file.lastPathComponent }
    let date = now()
    list.holdDone(done, for: names)
    run(
      { store in
        var reversals: [Reversal] = []
        var failure: (any Error)?
        for thought in changing {
          do {
            let before = (try? store.entry(at: thought.file).thought) ?? thought
            let after = try store.setDone(done, for: thought.id, at: date)
            reversals.append(Reversal(before: before, after: after))
          } catch {
            failure = error
            break
          }
        }
        return Attempt(value: reversals.isEmpty ? nil : reversals, failure: failure)
      },
      rollback: { [list] landed in
        let kept = Set((landed ?? []).map { $0.file.lastPathComponent })
        list.releaseDone(for: names.filter { !kept.contains($0) })
      },
      finish: { [self] reversals in record(.amend(reversals)) })
  }

  private func delete() {
    guard let thoughts = selectedThoughts() else { return }
    trash(thoughts) { count in
      count == 1
        ? String(localized: "Moved to the Trash. Press ⌘Z to put it back.")
        : String(localized: "Moved \(count) thoughts to the Trash. Press ⌘Z to undo.")
    }
  }

  private func trash(
    _ thoughts: [Thought], confirmation: @escaping @MainActor (Int) -> String
  ) {
    let ids = thoughts.map(\.id)
    let names = Set(thoughts.map { $0.file.lastPathComponent })
    let selected = list.selection
    let neighbor = list.neighbor(excluding: names)
    list.holdRemoval(of: names)
    list.selection = neighbor.map { [$0] } ?? []
    if neighbor == nil { list.focus = .input }
    run(
      { store in
        var landed: [TrashedFile] = []
        do {
          try store.delete(ids, landing: &landed)
          guard !landed.isEmpty else {
            throw ThoughtsError.notFound(ids.map(\.rawValue).joined(separator: ", "))
          }
          return Attempt(value: landed)
        } catch {
          return Attempt(value: landed.isEmpty ? nil : landed, failure: error)
        }
      },
      rollback: { [list] landed in
        let gone = Self.originalNames(of: landed ?? [])
        list.releaseRemoval(of: names.subtracting(gone))
        list.reselect(selected.filter { !gone.contains($0) }, ifStillOn: neighbor)
      },
      finish: { [self] files in
        list.releaseRemoval(of: names.subtracting(Self.originalNames(of: files)))
        record(.restore(files))
        let count = files.filter { Self.isThoughtFile($0.original) }.count
        list.confirm(confirmation(count), lingers: true)
      })
  }

  private static func originalNames(of files: [TrashedFile]) -> Set<String> {
    Set(files.map { $0.original.lastPathComponent })
  }

  private func clearDone() {
    let store: ThoughtStore
    do {
      store = ThoughtStore(folder: try location.resolve(), trash: trash)
    } catch let error as ThoughtsError {
      list.report(error)
      return
    } catch {
      list.tell(error.localizedDescription)
      return
    }
    let ids: Set<ThoughtID>? =
      list.strip.isFiltering || list.isSearching
      ? Set(list.shownByFilter.compactMap { $0.thought?.id }) : nil
    let label =
      list.strip.hashPrefix == nil && list.strip.selected.count == 1 ? list.strip.selected[0] : nil
    run(
      { store in
        var cleared: [Thought] = []
        do {
          try store.clearingDone(only: ids, landing: &cleared)
          return Attempt(value: cleared.isEmpty ? nil : cleared)
        } catch {
          return Attempt(value: cleared.isEmpty ? nil : cleared, failure: error)
        }
      },
      store: store,
      emptyNote: ids == nil
        ? String(localized: "Nothing is marked done")
        : String(localized: "Nothing here is marked done"),
      rollback: { _ in },
      fail: { [list] error in
        if let error = error as? ThoughtsError {
          list.report(error)
        } else {
          list.tell(error.localizedDescription)
        }
      },
      finish: { [self] cleared in
        record(.amend(cleared.map(Reversal.cleared)))
        list.confirm(Self.clearedLine(count: cleared.count, label: label), lingers: true)
      })
  }

  private static func clearedLine(count: Int, label: String?) -> String {
    guard let label else {
      return String(localized: "Cleared the done thoughts. Press ⌘Z to bring them back.")
    }
    return count == 1
      ? String(localized: "Cleared 1 done thought in \(label). Press ⌘Z to undo.")
      : String(localized: "Cleared \(count) done thoughts in \(label). Press ⌘Z to undo.")
  }

  private func submitName() {
    guard let field = list.nameField else { return }
    switch field.submit() {
    case .stay:
      break
    case .done:
      list.closeNameField()
    case .edit(let edit):
      list.closeNameField()
      relabel(edit)
    case .show(let name):
      list.closeNameField()
      list.showLabel(name)
    }
  }

  @discardableResult
  private func togglePicked() -> Bool {
    guard let picker = list.picker else { return false }
    guard let edit = picker.toggle() else {
      if let problem = picker.problem { list.tell(problem.message) }
      return false
    }
    if picker.isRows { relabel(edit) }
    return true
  }

  func relabel(_ edit: LabelEdit) {
    switch edit {
    case .set(let rows, let add, let remove):
      relabelRows(edit, rows: rows, add: add, remove: remove)
    case .rename(let from, let to):
      relabelFolder(edit, label: from) { LabelPickerModel.renamed($0, from: from, to: to) }
    case .delete(let name):
      relabelFolder(edit, label: name) { LabelPickerModel.deleted($0, name: name) }
    }
  }

  private func relabelFolder(
    _ edit: LabelEdit, label: String, retag: @escaping @Sendable ([String]) -> [String]
  ) {
    guard let store = makeStore() else { return }
    let shown = list.visible.map(\.fileName)
    guard !isSet(edit) else { return }
    let suppressing = !Self.isCasingOnly(edit)
    if suppressing { list.strip.suppress(label) }
    let oldIndex = list.strip.names.firstIndex { LabelRules.key($0) == LabelRules.key(label) }
    let oldName = oldIndex.map { list.strip.names[$0] } ?? label
    let inverse = list.strip.apply(edit)
    let hold = list.holdRows(shown)
    run(
      { store in
        var amendments: [Amendment] = []
        var before: [ThoughtID: [String]] = [:]
        var unreadable = 0
        for entry in try store.entries() {
          switch entry {
          case .thought(let fresh):
            let tags = retag(fresh.tags)
            guard tags != fresh.tags else { continue }
            before[fresh.id] = fresh.tags
            amendments.append(
              Amendment(
                id: fresh.id, file: fresh.file, expected: fresh.version, change: .tags(tags)))
          case .malformed(let file, _):
            let text = try? String(contentsOf: file, encoding: .utf8)
            let wanted = LabelRules.key(label)
            if Self.frontMatterTags(in: text ?? "").contains(where: { LabelRules.key($0) == wanted }
            ) {
              unreadable += 1
            }
          }
        }
        let outcome = try store.amendEach(amendments)
        let reversals = outcome.applied.map { thought in
          Reversal(
            id: thought.id, file: thought.file, version: thought.version,
            applied: .tags(thought.tags), previous: .tags(before[thought.id] ?? []))
        }
        return Attempt(
          value: Relabelled(
            applied: outcome.applied, reversals: reversals,
            skipped: unreadable + outcome.skipped.count))
      },
      store: store,
      rollback: { [list] _ in
        if suppressing { list.strip.release(label) }
        if let inverse { list.strip.perform(inverse) }
        list.releaseRows(hold)
      },
      finish: { [self] result in
        if suppressing { list.strip.release(label) }
        if result.skipped > 0, !Self.isCasingOnly(edit) {
          list.strip.perform(
            .insert(oldName, at: oldIndex ?? list.strip.names.count, selected: false))
        }
        list.replace(result.applied)
        list.releaseRows(hold)
        if let inverse { record(.folder(result.reversals, restoring: inverse)) }
        folderChip(edit, applied: result.applied.count, skipped: result.skipped)
      })
  }

  private func isSet(_ edit: LabelEdit) -> Bool {
    if case .set = edit { return true }
    return false
  }

  private static func isCasingOnly(_ edit: LabelEdit) -> Bool {
    if case .rename(let from, let to) = edit { return LabelRules.key(from) == LabelRules.key(to) }
    return false
  }

  nonisolated static func frontMatterTags(in text: String) -> [String] {
    let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(
      String.init)
    guard lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) == "---" else { return [] }
    var found: [String] = []
    var inTags = false
    for line in lines.dropFirst() {
      if line.trimmingCharacters(in: .whitespaces) == "---" { break }
      if line.hasPrefix("tags:") {
        inTags = true
        found += tokens(of: String(line.dropFirst(5)))
      } else if inTags, line.trimmingCharacters(in: .whitespaces).hasPrefix("-") {
        found += tokens(of: line.trimmingCharacters(in: .whitespaces).dropFirst())
      } else {
        inTags = false
      }
    }
    return found
  }

  private nonisolated static func tokens(of text: some StringProtocol) -> [String] {
    text.split(separator: ",").map {
      $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t[]\"'"))
    }.filter { !$0.isEmpty }
  }

  private func folderChip(_ edit: LabelEdit, applied: Int, skipped: Int) {
    let thoughts =
      applied == 1 ? String(localized: "1 thought") : String(localized: "\(applied) thoughts")
    switch edit {
    case .rename(let from, let to):
      if skipped > 0 {
        list.tell(String(localized: "Renamed in \(thoughts), skipped \(skipped)"))
      } else {
        list.confirm(
          String(
            localized:
              "Renamed \u{201C}\(from)\u{201D} to \u{201C}\(to)\u{201D} in \(thoughts). Press ⌘Z to undo."
          ), lingers: true)
      }
    case .delete(let name):
      if skipped > 0 {
        list.tell(String(localized: "Deleted from \(thoughts), skipped \(skipped)"))
      } else {
        list.confirm(
          String(
            localized: "Deleted \u{201C}\(name)\u{201D} from \(thoughts). Press ⌘Z to undo."),
          lingers: true)
      }
    case .set:
      break
    }
  }

  private func relabelRows(_ edit: LabelEdit, rows: [Thought], add: [String], remove: [String]) {
    var seen: Set<ThoughtID> = []
    let unique = rows.filter { seen.insert($0.id).inserted }
    guard !unique.isEmpty, let store = makeStore() else { return }
    list.strip.apply(edit)
    let ids = unique.map(\.id)
    let names = unique.map { $0.file.lastPathComponent }
    let hold = list.holdRows(names)
    var held: [ThoughtID: [String]] = [:]
    for (row, shown) in zip(unique, list.displayedTags(for: unique)) {
      held[row.id] = LabelPickerModel.retagged(shown, add: add, remove: remove)
    }
    list.holdTags(held)
    run(
      { store in
        var amendments: [Amendment] = []
        var before: [ThoughtID: [String]] = [:]
        var missing = 0
        for row in unique {
          guard case .thought(let fresh)? = try? store.entry(at: row.file) else {
            missing += 1
            continue
          }
          let tags = LabelPickerModel.retagged(fresh.tags, add: add, remove: remove)
          guard tags != fresh.tags else { continue }
          before[fresh.id] = fresh.tags
          amendments.append(
            Amendment(
              id: fresh.id, file: fresh.file, expected: fresh.version, change: .tags(tags)))
        }
        let outcome = try store.amendEach(amendments)
        let reversals = outcome.applied.map { thought in
          Reversal(
            id: thought.id, file: thought.file, version: thought.version,
            applied: .tags(thought.tags), previous: .tags(before[thought.id] ?? []))
        }
        return Attempt(
          value: Relabelled(
            applied: outcome.applied, reversals: reversals,
            skipped: missing + outcome.skipped.count))
      },
      store: store,
      rollback: { [list] _ in
        list.releaseTags(ids)
        list.releaseRows(hold)
      },
      finish: { [self] result in
        list.replace(result.applied)
        list.releaseTags(ids)
        list.releaseRows(hold)
        if !result.reversals.isEmpty { record(.amendEach(result.reversals)) }
        if result.skipped > 0 {
          list.tell(Self.skipLine(result.skipped))
        } else if !result.applied.isEmpty {
          let count = result.applied.count
          list.confirm(
            count == 1
              ? String(localized: "Labelled 1 thought. Press ⌘Z to undo.")
              : String(localized: "Labelled \(count) thoughts. Press ⌘Z to undo."),
            lingers: true)
        }
      })
  }

  private func saveEdit() {
    guard let session = list.editing, !session.isSaving else { return }
    let text = session.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let tagsChanged = session.tags != session.originalTags
    let unchangedText = text == session.original.trimmingCharacters(in: .whitespacesAndNewlines)
    let body = unchangedText ? session.original : text
    if !tagsChanged, unchangedText {
      list.perform(.cancelEdit)
      return
    }
    if text.isEmpty, !session.allowsBlank {
      list.tell(String(localized: "A thought can't be empty"))
      return
    }
    guard let store = makeStore() else { return }
    list.markEditSaving()
    enqueue { [self, weak list] in
      let outcome = await Self.storeWork.run { () -> EditOutcome in
        do {
          if tagsChanged {
            let amended = try store.amend([
              Amendment(
                id: session.id, file: session.file, expected: session.version,
                change: .textAndTags(body, session.tags))
            ])
            return .saved(amended[0])
          }
          return .saved(try store.setText(text, of: session.id, expected: session.version))
        } catch ThoughtsError.changedOnDisk {
          let fresh = try? store.entry(at: session.file).thought
          return .changed(fresh)
        } catch ThoughtsError.deletedOnDisk {
          return .deleted
        } catch let error as ThoughtsError {
          return .failed(ListModel.message(for: error))
        } catch {
          return .failed(error.localizedDescription)
        }
      }
      if case .saved(let saved) = outcome {
        record(
          .amend([
            Reversal(
              id: session.id, file: session.file, version: saved.version,
              applied: tagsChanged ? .textAndTags(body, session.tags) : .text(text),
              previous: tagsChanged
                ? .textAndTags(session.original, session.originalTags) : .text(session.original))
          ]))
      }
      list?.finishEdit(outcome, for: session.name)
    }
  }

  private func openSource() {
    guard let thoughts = selectedThoughts() else { return }
    guard thoughts.count == 1, let thought = thoughts.first else {
      list.tell(String(localized: "Select one thought to open its original"))
      return
    }
    guard let source = thought.source, SourceOpener.canOpen(source) else {
      list.tell(String(localized: "This thought has no original to open"))
      return
    }
    if !opener.open(source) {
      list.tell(String(localized: "Couldn't open the original. It may have moved."))
    }
  }

  private func showInFinder() {
    let entries = list.selectedEntries
    guard !entries.isEmpty else {
      list.tell(String(localized: "Select a thought first"))
      return
    }
    guard let store = makeStore() else { return }
    let files = entries.map { entry in
      switch entry {
      case .thought(let thought): store.imageURL(of: thought) ?? thought.file
      case .malformed(let file, _): file
      }
    }
    let present = files.filter { opener.exists($0) }
    guard !present.isEmpty else {
      list.tell(String(localized: "That file isn't there anymore"))
      return
    }
    opener.reveal(present)
    if present.count < files.count {
      list.tell(String(localized: "Some of those files aren't there anymore"))
    }
  }

  func enqueue(_ body: @escaping @MainActor () async -> Void) {
    let previous = pending
    busy += 1
    pending = Task { [weak self] in
      await previous?.value
      await body()
      self?.busy -= 1
    }
  }

  func makeStore() -> ThoughtStore? {
    do {
      return ThoughtStore(folder: try location.resolve(), trash: trash)
    } catch let error as ThoughtsError {
      list.tell(ListModel.message(for: error))
    } catch {
      list.tell(error.localizedDescription)
    }
    return nil
  }

  private func run<T: Sendable>(
    _ work: @escaping @Sendable (ThoughtStore) throws -> Attempt<T>,
    store given: ThoughtStore? = nil,
    emptyNote: String? = nil,
    rollback: @escaping @MainActor (T?) -> Void,
    fail: (@MainActor (any Error) -> Void)? = nil,
    finish: @escaping @MainActor (T) -> Void
  ) {
    guard let store = given ?? makeStore() else {
      rollback(nil)
      return
    }
    enqueue { [weak list] in
      let attempt: Attempt<T>
      do {
        attempt = try await Self.storeWork.run { try work(store) }
      } catch {
        attempt = Attempt(failure: error)
      }
      if let value = attempt.value {
        finish(value)
      } else if attempt.failure == nil, let emptyNote {
        list?.tell(emptyNote)
      }
      guard let failure = attempt.failure else { return }
      rollback(attempt.value)
      if let fail {
        fail(failure)
      } else if let error = failure as? ThoughtsError {
        list?.tell(ListModel.message(for: error))
      } else {
        list?.tell(failure.localizedDescription)
      }
    }
  }
}

struct Relabelled: Sendable {
  let applied: [Thought]
  let reversals: [Reversal]
  let skipped: Int
}

struct Attempt<T: Sendable>: Sendable {
  var value: T?
  var failure: (any Error)?

  init(value: T?, failure: (any Error)? = nil) {
    self.value = value
    self.failure = failure
  }

  init(failure: any Error) {
    self.failure = failure
  }
}

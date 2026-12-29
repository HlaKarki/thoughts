import Foundation
import Observation
import ThoughtsCore

extension ThoughtEntry {
  var file: URL {
    switch self {
    case .thought(let thought): thought.file
    case .malformed(let file, _): file
    }
  }

  var fileName: String { file.lastPathComponent }

  var thought: Thought? {
    if case .thought(let thought) = self { thought } else { nil }
  }

  var isCleared: Bool {
    if case .thought(let thought) = self { thought.cleared } else { false }
  }
}

struct EditSession: Equatable {
  let name: String
  let id: ThoughtID
  let file: URL
  var version: FileVersion
  let original: String
  let allowsBlank: Bool
  var text: String
  var tags: [String] = []
  var originalTags: [String] = []
  var isSaving = false
}

struct InputLabels {
  let read: () -> [String]
  let write: ([String]) -> Void
}

enum EditOutcome: Sendable {
  case saved(Thought)
  case changed(Thought?)
  case deleted
  case failed(String)
}

@MainActor
@Observable
final class ListModel {
  @ObservationIgnored private let index: SearchIndex
  @ObservationIgnored private let live: LiveIndex
  @ObservationIgnored private let location: StorageLocation
  @ObservationIgnored private let probe: StorageProbe
  @ObservationIgnored private let probing = BlockingQueue(
    "thoughts.storage-probe", concurrent: true)
  @ObservationIgnored private let mounts: MountSignal
  @ObservationIgnored private var isRetryingStorage = false
  @ObservationIgnored private var keepsFeedback = false
  @ObservationIgnored private var feedbackTask: Task<Void, Never>?
  @ObservationIgnored private let feedbackDelay: @Sendable (Duration) async throws -> Void
  @ObservationIgnored private let storageRetry: @Sendable () async throws -> Void
  @ObservationIgnored private var birthDates: [String: Date] = [:]
  @ObservationIgnored private var searchTask: Task<Void, Never>?
  @ObservationIgnored private var queuedSelect: (name: String, extend: Bool, toggle: Bool)?
  @ObservationIgnored private var pendingReveal: [String] = []
  @ObservationIgnored private var isRevealing = false
  @ObservationIgnored private var restored: Set<String> = []
  @ObservationIgnored private let searchDelay: Duration
  @ObservationIgnored var onCommand: ((KeyCommand) -> Void)?
  @ObservationIgnored var onPreviewChange: ((Thought?) -> Void)?

  let strip: LabelStripModel
  private(set) var picker: LabelPickerModel?
  private(set) var labelMenu: LabelMenuModel?
  @ObservationIgnored private var labelMenuReturn: Focus = .input
  @ObservationIgnored private var pickerReturn: Focus = .input
  private(set) var nameField: LabelNameModel?
  @ObservationIgnored private var nameReturn: Focus = .input
  @ObservationIgnored var inputLabels: InputLabels?
  private(set) var entries: [ThoughtEntry] = [] {
    didSet { labelCounts = Self.counts(in: entries) }
  }
  private(set) var labelCounts: [String: Int] = [:]
  private(set) var feedback: Feedback?
  private(set) var storageProblem: String? {
    didSet {
      guard storageProblem != oldValue else { return }
      storageEpoch += 1
      toldRestartFailure = nil
      storageFeedback = storageProblem.map { Feedback(kind: .message, text: $0) }
      if storageProblem == nil {
        storageWatch?.cancel()
        storageWatch = nil
        if let oldValue, feedback?.text == oldValue { feedback = nil }
      } else {
        isPreviewing = false
        closeMenu()
        closePicker()
        closeLabelMenu()
        closeNameField()
        watchForStorage()
      }
    }
  }
  @ObservationIgnored private var storageWatch: Task<Void, Never>?
  @ObservationIgnored private var storageCheck: Task<Void, Never>?
  @ObservationIgnored private var storageRecheck = false
  @ObservationIgnored private var storageEpoch = 0
  @ObservationIgnored private var toldRestartFailure: String?
  private var storageFeedback: Feedback?
  @ObservationIgnored private var isPanelShown = false
  private(set) var addedCount = 0
  private(set) var matches: Set<String>?
  private var earlierMatches: Set<String> = []
  private(set) var imageExcerpts: [String: String] = [:]
  var now = Date()
  var selection: [String] = [] {
    didSet {
      guard selection != oldValue else { return }
      followsCursor = !holdsScroll
      if !isRevealing { pendingReveal = [] }
      if isMenuOpen, selection.isEmpty { closeMenu() }
      if picker?.isRows == true, selection.isEmpty { closePicker() }
      settlePreview()
      if isPreviewing { onPreviewChange?(previewThought) }
    }
  }
  @ObservationIgnored private(set) var followsCursor = true
  @ObservationIgnored private var holdsScroll = false
  private(set) var pendingRemoval: Set<String> = []
  private(set) var pendingDone: [String: Bool] = [:]
  private(set) var pendingTags: [ThoughtID: (tags: [String], count: Int)] = [:]
  private var writing: [UUID: [String]] = [:]
  @ObservationIgnored private var lastSaved: String?
  private(set) var isMenuOpen = false
  var isPickerOpen: Bool { picker != nil }
  var isLabelMenuOpen: Bool { labelMenu != nil }
  var isNameOpen: Bool { nameField != nil }
  private(set) var isPreviewing = false {
    didSet {
      if isPreviewing != oldValue { onPreviewChange?(isPreviewing ? previewThought : nil) }
    }
  }
  var menuQuery = "" {
    didSet {
      if menuQuery != oldValue { menuHighlight = 0 }
    }
  }
  var menuHighlight = 0
  let hover = RowHover()
  @ObservationIgnored private var menuRows = PointerMap<String>()
  private(set) var editing: EditSession?
  var focus: Focus = .input {
    didSet {
      guard focus != oldValue else { return }
      if isPanelShown, !keepsFeedback { endFeedback() }
      if oldValue == .list, focus != .list { isPreviewing = false }
      if oldValue == .edit, focus != .picker { commitEditOnLeave() }
    }
  }
  var query = "" {
    didSet {
      guard query != oldValue else { return }
      pendingReveal = []
      syncHashPrefix()
      scheduleSearch()
    }
  }

  init(
    index: SearchIndex, live: LiveIndex, location: StorageLocation,
    searchDelay: Duration = .milliseconds(80), probe: StorageProbe? = nil,
    mounts: MountSignal = .live,
    feedbackDelay: @escaping @Sendable (Duration) async throws -> Void = {
      try await Task.sleep(for: $0)
    },
    storageRetry: @escaping @Sendable () async throws -> Void = {
      try await Task.sleep(for: .seconds(2))
    }
  ) {
    self.index = index
    self.live = live
    self.location = location
    self.probe = probe ?? .live(location: location, live: live)
    self.mounts = mounts
    self.searchDelay = searchDelay
    self.feedbackDelay = feedbackDelay
    self.storageRetry = storageRetry
    strip = LabelStripModel(
      store: .catalog(LabelCatalog(location: location), folder: { try location.configuredFolder() })
    )
    strip.onFailure = { [weak self] in self?.tell($0) }
    strip.onOp = { [weak self] in self?.retagPending(for: $0) }
    strip.onNamesChange = { [weak self] in self?.namesDidChange() }
    strip.onFilterChange = { [weak self] in self?.writing = [:] }
  }

  var editText: String {
    get { editing?.text ?? "" }
    set { editing?.text = newValue }
  }

  var visible: [ThoughtEntry] { rows(keeping: keptRows) }

  var shownByFilter: [ThoughtEntry] { rows(keeping: writtenRows) }

  private func rows(keeping kept: Set<String>) -> [ThoughtEntry] {
    var shown: [ThoughtEntry]
    if matches != nil {
      shown = entries.filter { passesSearch($0, keeping: kept) }
    } else {
      shown = entries.filter { !$0.isCleared }
    }
    if strip.isFiltering {
      shown = shown.filter { passesFilter($0, keeping: kept) }
    }
    guard !pendingRemoval.isEmpty else { return shown }
    return shown.filter { !pendingRemoval.contains($0.fileName) }
  }

  private var writtenRows: Set<String> { Set(writing.values.joined()) }

  private var keptRows: Set<String> {
    var names = writtenRows
    if let editing { names.insert(editing.name) }
    if case .rows(let rows) = picker?.target {
      names.formUnion(rows.map { $0.file.lastPathComponent })
    }
    return names
  }

  private func passesSearch(_ entry: ThoughtEntry, keeping kept: Set<String>) -> Bool {
    guard let matches else { return true }
    guard case .thought(let thought) = entry else { return false }
    let id = thought.id.rawValue
    return matches.contains(id) || earlierMatches.contains(id) && kept.contains(entry.fileName)
  }

  private func passesFilter(_ entry: ThoughtEntry, keeping kept: Set<String>) -> Bool {
    if kept.contains(entry.fileName) { return true }
    return switch entry {
    case .thought(let thought): strip.admits(thought, name: entry.fileName)
    case .malformed: strip.admitsOther(name: entry.fileName)
    }
  }

  func countHiddenByFilter(_ entries: [ThoughtEntry]) -> Int {
    entries.count { !passesFilter($0, keeping: []) }
  }

  private var offStrip: Set<String> {
    guard strip.isFiltering else { return [] }
    let kept = keptRows
    return Set(entries.filter { !passesFilter($0, keeping: kept) }.map(\.fileName))
  }

  private func filteredOut(held: Set<String>) -> Set<String> {
    let byLabel = !SearchQuery(searchText).filters.labels.isEmpty
    let kept = keptRows
    let missed = entries.filter {
      (byLabel || held.contains($0.fileName) || $0.fileName == lastSaved)
        && !passesSearch($0, keeping: kept)
    }
    return offStrip.union(missed.map(\.fileName))
  }

  func movingSelectionOffFilteredRows(_ change: () -> Void) {
    guard !selection.isEmpty else { return change() }
    let before = visible.map(\.fileName)
    let held = keptRows
    change()
    moveSelection(off: filteredOut(held: held).intersection(before).intersection(selection))
  }

  private func leaveHiddenRows() {
    guard !selection.isEmpty else { return }
    moveSelection(off: Set(selection).subtracting(visible.map(\.fileName)))
  }

  private func moveSelection(off gone: Set<String>) {
    guard labelMenu == nil, !gone.isEmpty else { return }
    let stillSelected = selection.filter { !gone.contains($0) }
    let shown = visible.map(\.fileName)
    let aClickWillSelect = queuedSelect.map { shown.contains($0.name) } ?? false
    guard stillSelected.isEmpty, focus == .list, !aClickWillSelect else {
      holdsScroll = true
      selection = stillSelected
      holdsScroll = false
      return
    }
    let next =
      Self.neighbor(of: gone, in: entries.map(\.fileName), where: Set(shown).contains)
      ?? shown.first
    selection = next.map { [$0] } ?? []
    if next == nil {
      keepsFeedback = true
      focus = .input
      keepsFeedback = false
    }
  }

  func holdRows(_ names: [String]) -> UUID {
    let hold = UUID()
    writing[hold] = names
    return hold
  }

  func releaseRows(_ hold: UUID) {
    movingSelectionOffFilteredRows { writing[hold] = nil }
  }

  func isDone(_ thought: Thought) -> Bool {
    pendingDone[thought.file.lastPathComponent] ?? (thought.done != nil)
  }

  func holdRemoval(of names: Set<String>) {
    pendingRemoval.formUnion(names)
  }

  func releaseRemoval(of names: Set<String>) {
    pendingRemoval.subtract(names)
  }

  func holdDone(_ done: Bool, for names: [String]) {
    for name in names { pendingDone[name] = done }
  }

  func releaseDone(for names: [String]) {
    for name in names { pendingDone[name] = nil }
  }

  private func settlePending() {
    guard !pendingRemoval.isEmpty || !pendingDone.isEmpty else { return }
    var present: [String: Bool] = [:]
    for case .thought(let thought) in entries {
      present[thought.file.lastPathComponent] = thought.done != nil
    }
    pendingRemoval.formIntersection(entries.map(\.fileName))
    pendingDone = pendingDone.filter { name, done in
      guard let actual = present[name] else { return false }
      return actual != done
    }
  }

  var searchText: String {
    HashtagToken.searchPrefix(in: query, names: strip.names)?.rest ?? query
  }

  var searchTerms: [String] {
    SearchHighlight.terms(in: searchText)
  }

  var isSearching: Bool {
    !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var emptyFilterMessage: String? {
    guard visible.isEmpty, !isSearching, strip.isFiltering else { return nil }
    return String(localized: "No thoughts in \(strip.activeNames.joined(separator: ", "))")
  }

  private func syncHashPrefix() {
    strip.hashPrefix = HashtagToken.searchPrefix(in: query, names: strip.names)?.prefix
  }

  private func namesDidChange() {
    let before = strip.hashPrefix
    syncHashPrefix()
    if strip.hashPrefix != before { scheduleSearch() }
  }

  func noteSaved(_ save: ManualSave) {
    strip.keepSaved(save.file.lastPathComponent, tags: save.tags)
  }

  var selectedEntries: [ThoughtEntry] {
    let chosen = Set(selection)
    return visible.filter { chosen.contains($0.fileName) }
  }

  var menuItems: [ActionItem] {
    let labels = LabelMenu(
      selected: strip.selected.count == 1 ? strip.selected[0] : nil, canFilter: strip.isShown)
    return ActionCatalog.filter(
      ActionCatalog.items(for: selectedEntries, labels: labels), by: menuQuery)
  }

  var hoveredRow: String? {
    isMenuOpen ? nil : hover.row
  }

  func placeMenuRow(_ id: String, at frame: CGRect?) {
    menuRows.place(id, at: frame)
  }

  func listPointerMoved(to point: CGPoint?) {
    guard isPanelShown else { return }
    hover.pointerMoved(to: point)
  }

  func menuPointerMoved(to point: CGPoint?) {
    guard isMenuOpen, let id = menuRows.item(at: point),
      let row = menuItems.firstIndex(where: { $0.id == id }), row != menuHighlight
    else { return }
    menuHighlight = row
  }

  var previewThought: Thought? {
    guard selection.count == 1 else { return nil }
    return selectedEntries.first?.thought
  }

  func settlePreview() {
    if isPreviewing, previewThought == nil { isPreviewing = false }
  }

  func expectRestored(_ names: [String]) {
    restored.formUnion(names)
  }

  func reveal(_ names: [String]) {
    guard !names.isEmpty, focus != .edit, focus != .menu, focus != .picker, focus != .name,
      focus != .labelMenu
    else {
      return
    }
    let hidden = offStrip
    pendingReveal = names.filter { !hidden.contains($0) }
    settleReveal()
  }

  private func settleReveal() {
    guard !pendingReveal.isEmpty else { return }
    let shown = visible.map(\.fileName)
    guard pendingReveal.allSatisfy(shown.contains) else { return }
    let wanted = Set(pendingReveal)
    pendingReveal = []
    isRevealing = true
    defer { isRevealing = false }
    if focus != .list { focus = .list }
    selection = shown.filter { wanted.contains($0) }
  }

  func neighbor(excluding names: Set<String>) -> String? {
    Self.neighbor(of: names, in: visible.map(\.fileName)) { !names.contains($0) }
  }

  private static func neighbor(
    of leaving: Set<String>, in all: [String], where stays: (String) -> Bool
  ) -> String? {
    guard let first = all.firstIndex(where: leaving.contains),
      let last = all.lastIndex(where: leaving.contains)
    else { return nil }
    return all[..<first].last(where: stays) ?? all[(last + 1)...].first(where: stays)
  }

  func reselect(_ names: [String], ifStillOn neighbor: String?) {
    guard focus == .list, let neighbor, selection == [neighbor], !names.isEmpty else { return }
    selection = names
  }

  func start() {
    load()
    mounts.observe { [weak self] in
      guard let self else { return }
      Task { await self.checkStorage() }
    }
    do {
      try live.start { [weak self] result in
        Task { @MainActor in self?.receive(result) }
      }
    } catch let error as ThoughtsError {
      report(error)
    } catch {
      tell(error.localizedDescription)
    }
  }

  func load() {
    do {
      let fresh = try index.entries(includeCleared: true)
      movingSelectionOffFilteredRows {
        entries = fresh
        strip.refresh(from: entries)
        settlePending()
        now = Date()
        refreshMatches(reloading: true)
        settleReveal()
      }
      pruneSelection()
      endEditIfDeleted()
    } catch let error as ThoughtsError {
      report(error)
    } catch {
      tell(error.localizedDescription)
    }
  }

  func apply(_ changes: IndexChanges) {
    guard !changes.isEmpty else { return }
    let held = Set(entries.map(\.fileName))
    load()
    let appeared = Set(entries.map(\.fileName)).subtracting(held)
    let brandNew = appeared.subtracting(restored)
    restored.subtract(appeared)
    if !brandNew.isEmpty { addedCount += 1 }
  }

  func date(of entry: ThoughtEntry) -> Date? {
    switch entry {
    case .thought(let thought):
      return thought.created
    case .malformed(let file, _):
      if let known = birthDates[file.lastPathComponent] { return known }
      let born = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate
      if let born { birthDates[file.lastPathComponent] = born }
      return born
    }
  }

  func moveSelection(by delta: Int, extend: Bool) {
    let names = visible.map(\.fileName)
    guard !names.isEmpty else { return }
    guard let anchor = selection.first.flatMap(names.firstIndex(of:)) else {
      selection = [names[0]]
      return
    }
    let cursor = selection.last.flatMap(names.firstIndex(of:)) ?? anchor
    let target = min(max(cursor + delta, 0), names.count - 1)
    selection = extend ? Self.range(from: anchor, to: target, in: names) : [names[target]]
  }

  private func leavesList(by delta: Int) -> Bool {
    let names = visible.map(\.fileName)
    guard let cursor = selection.last.flatMap(names.firstIndex(of:)) else { return false }
    return delta < 0 ? cursor == 0 : cursor == names.count - 1
  }

  func select(_ name: String, extend: Bool, toggle: Bool = false) {
    if editing?.name == name { return }
    if let session = editing {
      guard !session.isSaving else { return }
      queuedSelect = (name, extend, toggle)
      perform(.saveEdit)
      if editing == nil {
        runQueuedSelect()
      } else if editing?.isSaving != true {
        queuedSelect = nil
      }
      return
    }
    focus = .list
    let names = visible.map(\.fileName)
    guard let target = names.firstIndex(of: name) else { return }
    holdsScroll = true
    defer { holdsScroll = false }
    if toggle {
      if selection.contains(name) {
        selection.removeAll { $0 == name }
      } else {
        selection.append(name)
      }
      return
    }
    guard extend, let anchor = selection.first.flatMap(names.firstIndex(of:)) else {
      selection = [name]
      return
    }
    selection = Self.range(from: anchor, to: target, in: names)
  }

  func thoughtCount(carrying name: String) -> Int {
    labelCounts[LabelRules.key(name)] ?? 0
  }

  private static func counts(in entries: [ThoughtEntry]) -> [String: Int] {
    var counts: [String: Int] = [:]
    for case .thought(let thought) in entries where !thought.cleared {
      for key in Set(thought.tags.map(LabelRules.key)) { counts[key, default: 0] += 1 }
    }
    return counts
  }

  func perform(_ command: KeyCommand) {
    if let storageProblem, Self.needsStorage(command) {
      tell(storageProblem)
      return
    }
    switch command {
    case .move(let delta):
      guard !visible.isEmpty else { return }
      if focus == .list, leavesList(by: delta) {
        selection = []
        focus = delta < 0 ? .search : .input
        return
      }
      focus = .list
      moveSelection(by: delta, extend: false)
    case .type(let text):
      selection = []
      if query.isEmpty {
        focus = .input
      } else {
        focus = .search
        query += text
        return
      }
    case .extend(let delta):
      moveSelection(by: delta, extend: true)
    case .selectNewest:
      guard let newest = visible.last else { return }
      focus = .list
      selection = [newest.fileName]
    case .selectAll:
      guard !visible.isEmpty else { return }
      focus = .list
      selection = visible.map(\.fileName)
    case .focusSearch:
      isPreviewing = false
      focus = .search
    case .clearSearch:
      query = ""
      focus = .input
    case .stepLabel(let delta):
      strip.step(delta)
      leaveHiddenRows()
      return
    case .backToAll:
      pick(nil, .click)
      return
    case .clearHashtag:
      dropHashtagToken()
      return
    case .pickHashtag:
      if let token = HashtagToken.searchPrefix(in: query, names: strip.names),
        let first = HashtagToken.ranked(token.prefix, in: strip.names).first
      {
        pick(first, .click)
      }
      return
    case .backToInput:
      if isPreviewing {
        isPreviewing = false
        return
      }
      selection = []
      focus = .input
    case .preview:
      if isPreviewing {
        isPreviewing = false
      } else if previewThought != nil {
        isPreviewing = true
      } else {
        tell(
          selection.isEmpty
            ? String(localized: "Select a thought first")
            : String(localized: "Select one thought to preview"))
      }
      return
    case .togglePreviewSize:
      guard isPreviewing else { return }
    case .actionsMenu:
      isPreviewing = false
      openMenu()
      return
    case .menuMove(let delta):
      let last = menuItems.count - 1
      guard last >= 0 else { return }
      menuHighlight = min(max(menuHighlight + delta, 0), last)
      return
    case .menuClose:
      closeMenu()
      return
    case .openLabels:
      openPicker(from: focus)
      return
    case .pickerMove(let delta):
      picker?.moveHighlight(delta)
      return
    case .pickerClose:
      closePicker()
      return
    case .labelMenuMove(let delta):
      labelMenu?.moveHighlight(delta)
      return
    case .openLabelMenu:
      openLabelMenu()
      return
    case .labelMenuPick:
      if let name = labelMenu?.highlightedName { pickLabel(name, .click) }
      return
    case .labelMenuToggle:
      if let name = labelMenu?.highlightedName { pickLabel(name, .command) }
      return
    case .labelMenuClose:
      closeLabelMenu()
      return
    case .newLabel:
      openNameField(.new)
      return
    case .renameLabel(let name):
      openNameField(.rename(name))
      return
    case .nameClose:
      closeNameField()
      return
    case .ignore:
      return
    case .menuRun:
      runMenuItem()
      return
    case .edit:
      isPreviewing = false
      beginEdit()
      return
    case .cancelEdit:
      cancelEdit()
      return
    default:
      break
    }
    onCommand?(command)
  }

  private func commitEditOnLeave() {
    guard let session = editing, !session.isSaving else { return }
    perform(.saveEdit)
    if editing != nil, editing?.isSaving != true {
      keepsFeedback = true
      focus = .edit
      keepsFeedback = false
    }
  }

  private func beginEdit() {
    guard selection.count == 1, let entry = selectedEntries.first else {
      tell(
        selection.isEmpty
          ? String(localized: "Select a thought first")
          : String(localized: "Select one thought to edit"))
      return
    }
    guard let thought = entry.thought else {
      tell(String(localized: "That file can't be read, so it can't be edited"))
      return
    }
    let name = thought.file.lastPathComponent
    if let session = editing {
      if session.name == name { focus = .edit }
      return
    }
    let text: String
    let allowsBlank: Bool
    switch thought.content {
    case .text(let value):
      text = value
      allowsBlank = false
    case .image(_, let note):
      text = note
      allowsBlank = true
    }
    editing = EditSession(
      name: name, id: thought.id, file: thought.file, version: thought.version, original: text,
      allowsBlank: allowsBlank, text: text, tags: thought.tags, originalTags: thought.tags)
    focus = .edit
  }

  private func cancelEdit() {
    guard editing?.isSaving != true else { return }
    movingSelectionOffFilteredRows {
      editing = nil
      if focus == .edit { focus = .list }
    }
  }

  private func endEdit() {
    movingSelectionOffFilteredRows {
      editing = nil
      if picker?.isEdit == true { dismissPicker(to: .list) }
      if focus == .edit { focus = .list }
    }
    runQueuedSelect()
  }

  private func runQueuedSelect() {
    guard let next = queuedSelect else { return }
    queuedSelect = nil
    select(next.name, extend: next.extend, toggle: next.toggle)
  }

  private func endEditIfDeleted() {
    guard let name = editing?.name, !entries.contains(where: { $0.fileName == name }) else {
      return
    }
    endEdit()
    tell(String(localized: "This thought was deleted."))
  }

  func markEditSaving() {
    editing?.isSaving = true
  }

  func finishEdit(_ outcome: EditOutcome, for name: String) {
    let current = editing?.name == name
    if current { editing?.isSaving = false }
    switch outcome {
    case .saved(let thought):
      lastSaved = name
      replace(thought)
      if current { endEdit() }
    case .changed(let fresh):
      load()
      guard current, editing?.name == name else { return }
      guard let fresh else {
        endEdit()
        tell(String(localized: "That thought changed on disk"))
        return
      }
      replace(fresh)
      editing?.version = fresh.version
      rebaseEditTags(onto: fresh.tags)
      queuedSelect = nil
      closeLabelMenu()
      focus = .edit
      tell(String(localized: "Changed on disk. Press Enter again to save your text."))
    case .deleted:
      load()
      if current, editing?.name == name { endEdit() }
      tell(String(localized: "This thought was deleted."))
    case .failed(let message):
      if current {
        queuedSelect = nil
        closeLabelMenu()
        focus = .edit
      }
      tell(message)
    }
  }

  func replace(_ thoughts: [Thought]) {
    var updated = entries
    var positions: [String: Int] = [:]
    for (position, entry) in updated.enumerated() where positions[entry.fileName] == nil {
      positions[entry.fileName] = position
    }
    var changed = false
    for thought in thoughts {
      guard let position = positions[thought.file.lastPathComponent] else { continue }
      updated[position] = .thought(thought)
      changed = true
    }
    if changed { movingSelectionOffFilteredRows { entries = updated } }
  }

  private func retagPending(for op: StripOp) {
    let retag: ([String]) -> [String]
    switch op {
    case .rename(let from, let to): retag = { LabelPickerModel.renamed($0, from: from, to: to) }
    case .delete(let name): retag = { LabelPickerModel.deleted($0, name: name) }
    case .insert: return
    }
    if let inputLabels {
      let picked = inputLabels.read()
      if retag(picked) != picked { inputLabels.write(retag(picked)) }
    }
    if var session = editing {
      session.tags = retag(session.tags)
      session.originalTags = retag(session.originalTags)
      editing = session
    }
  }

  private func rebaseEditTags(onto fresh: [String]) {
    guard let session = editing else { return }
    let have = Set(session.tags.map(LabelRules.key))
    let was = Set(session.originalTags.map(LabelRules.key))
    let added = session.tags.filter { !was.contains(LabelRules.key($0)) }
    let removed = session.originalTags.filter { !have.contains(LabelRules.key($0)) }
    editing?.tags = LabelPickerModel.retagged(fresh, add: added, remove: removed)
    editing?.originalTags = fresh
  }

  private func replace(_ thought: Thought) {
    guard
      let position = entries.firstIndex(where: { $0.fileName == thought.file.lastPathComponent })
    else { return }
    entries[position] = .thought(thought)
  }

  private func scheduleSearch() {
    searchTask?.cancel()
    searchTask = nil
    guard isSearching, searchDelay > .zero else {
      runSearch()
      return
    }
    searchTask = Task { [weak self, searchDelay] in
      try? await Task.sleep(for: searchDelay)
      guard !Task.isCancelled else { return }
      self?.runSearch()
    }
  }

  private func runSearch() {
    refreshMatches()
    pruneSelection()
  }

  @discardableResult
  func fieldDidTakeFocus(_ field: Focus) -> Bool {
    guard !isMenuOpen || field == .menu, !isPickerOpen || field == .picker,
      !isLabelMenuOpen || field == .labelMenu, !isNameOpen || field == .name
    else { return false }
    focus = field
    return true
  }

  func closeMenu() {
    guard isMenuOpen else { return }
    isMenuOpen = false
    menuQuery = ""
    focus = .list
  }

  func displayedTags(for thoughts: [Thought]) -> [[String]] {
    let latest = Dictionary(
      entries.compactMap { $0.thought.map { ($0.id, $0.tags) } },
      uniquingKeysWith: { first, _ in first })
    return thoughts.map { pendingTags[$0.id]?.tags ?? latest[$0.id] ?? $0.tags }
  }

  func holdTags(_ tags: [ThoughtID: [String]]) {
    for (id, next) in tags {
      pendingTags[id] = (next, (pendingTags[id]?.count ?? 0) + 1)
    }
  }

  func releaseTags(_ ids: [ThoughtID]) {
    for id in ids {
      guard let held = pendingTags[id] else { continue }
      pendingTags[id] = held.count > 1 ? (held.tags, held.count - 1) : nil
    }
  }

  func openInputLabels() {
    if focus == .edit {
      focus = .input
      if focus == .edit { return }
    }
    openPicker(from: .input)
  }

  private func openPicker(from origin: Focus) {
    guard picker == nil, labelMenu == nil, !isMenuOpen else { return }
    let target: LabelPickerModel.Target
    let current: () -> [[String]]
    var write: ([String]) -> Void = { _ in }
    switch origin {
    case .input:
      guard let inputLabels else { return }
      target = .input
      current = { [inputLabels.read()] }
      write = inputLabels.write
    case .list:
      let entries = selectedEntries
      guard !entries.isEmpty else {
        tell(String(localized: "Select a thought first"))
        return
      }
      let thoughts = entries.compactMap(\.thought)
      guard !thoughts.isEmpty else {
        tell(String(localized: "That file can't be read"))
        return
      }
      target = .rows(thoughts)
      current = { [weak self] in self?.displayedTags(for: thoughts) ?? thoughts.map(\.tags) }
    case .edit:
      guard editing != nil else { return }
      target = .edit
      current = { [weak self] in [self?.editing?.tags ?? []] }
      write = { [weak self] in self?.editing?.tags = $0 }
    default:
      return
    }
    isPreviewing = false
    pickerReturn = origin
    picker = LabelPickerModel(target: target, strip: strip, current: current, write: write)
    focus = .picker
  }

  func closePicker() {
    guard picker != nil else { return }
    dismissPicker(to: pickerReturn == .edit && editing == nil ? .list : pickerReturn)
  }

  func openLabelMenu() {
    guard labelMenu == nil, picker == nil, nameField == nil, !isMenuOpen, strip.isShown
    else { return }
    isPreviewing = false
    labelMenuReturn = focus
    labelMenu = LabelMenuModel(
      strip: strip, count: { [weak self] in self?.thoughtCount(carrying: $0) ?? 0 })
    focus = .labelMenu
    if focus != .labelMenu { labelMenu = nil }
  }

  func closeLabelMenu() {
    guard labelMenu != nil else { return }
    labelMenu = nil
    keepsFeedback = true
    focus = labelMenuReturn == .edit && editing == nil ? .list : labelMenuReturn
    keepsFeedback = false
    leaveHiddenRows()
  }

  func pickLabel(_ name: String, _ kind: LabelPick) {
    guard labelMenu != nil else { return }
    pick(name, kind)
    if kind == .click {
      closeLabelMenu()
    } else {
      labelMenu?.keepHighlight(on: name)
    }
  }

  func showLabel(_ name: String) {
    strip.choose(name)
    dropHashtagToken()
    leaveHiddenRows()
  }

  private func dropHashtagToken() {
    if let token = HashtagToken.searchPrefix(in: query, names: strip.names) {
      query = token.rest
    }
  }

  func pick(_ name: String?, _ kind: LabelPick) {
    let token = HashtagToken.searchPrefix(in: query, names: strip.names)
    switch (name, kind) {
    case (nil, _):
      strip.select(nil)
    case (let name?, .click):
      if token == nil { strip.select(name) } else { strip.choose(name) }
    case (let name?, .command):
      if token == nil { strip.toggle(name) } else { strip.addToFilter(name) }
    case (let name?, .add):
      strip.addToFilter(name)
    }
    if token != nil { dropHashtagToken() }
    leaveHiddenRows()
  }

  func openNameField(_ mode: LabelNameMode) {
    guard nameField == nil else { return }
    closeMenu()
    closePicker()
    closeLabelMenu()
    isPreviewing = false
    nameReturn = focus
    nameField = LabelNameModel(mode: mode, strip: strip)
    focus = .name
  }

  func closeNameField() {
    guard nameField != nil else { return }
    nameField = nil
    keepsFeedback = true
    focus = nameReturn == .edit && editing == nil ? .list : nameReturn
    keepsFeedback = false
  }

  private func dismissPicker(to back: Focus) {
    movingSelectionOffFilteredRows {
      picker = nil
      keepsFeedback = true
      focus = back
      keepsFeedback = false
    }
  }

  private func openMenu() {
    guard selection.isEmpty || !selectedEntries.isEmpty else {
      tell(String(localized: "Select a thought first"))
      return
    }
    closeLabelMenu()
    closePicker()
    closeNameField()
    menuQuery = ""
    menuHighlight = 0
    isMenuOpen = true
    focus = .menu
  }

  private func runMenuItem() {
    let items = menuItems
    let command = items.indices.contains(menuHighlight) ? items[menuHighlight].command : nil
    closeMenu()
    if let command { perform(command) }
  }

  func tell(_ text: String) {
    present(Feedback(kind: .message, text: text))
  }

  func confirm(_ text: String, lingers: Bool = false) {
    guard isPanelShown else { return }
    present(Feedback(kind: .confirmation, text: text, lingers: lingers))
  }

  private func present(_ next: Feedback) {
    feedback = next
    armFeedbackEnd()
  }

  private func endFeedback() {
    feedbackTask?.cancel()
    feedbackTask = nil
    feedback = nil
  }

  func panelWillShow() {
    focus = editing == nil ? .input : .edit
    if editing == nil { selection = [] }
    now = Date()
    panelDidShow()
  }

  func panelWillRefocus() {
    now = Date()
    let gone =
      focus == .edit && editing == nil || focus == .menu && !isMenuOpen
      || focus == .picker && picker == nil || focus == .labelMenu && labelMenu == nil
      || focus == .name && nameField == nil
    if gone { focus = .input }
  }

  func panelDidShow() {
    isPanelShown = true
    hover.clear()
    armFeedbackEnd()
    Task { await checkStorage() }
    live.refresh()
  }

  var shownFeedback: Feedback? {
    feedback ?? storageFeedback
  }

  func storageRepointed() {
    strip.reloadSaved()
    storageEpoch += 1
    storageProblem = nil
  }

  func checkStorage() async {
    storageRecheck = true
    if let storageCheck { return await storageCheck.value }
    let check = Task { [weak self] in
      while let self, self.storageRecheck {
        self.storageRecheck = false
        if self.storageProblem == nil {
          await self.probeStorage()
        } else {
          await self.retryStorage()
        }
      }
      self?.storageCheck = nil
    }
    storageCheck = check
    await check.value
  }

  private func probeStorage() async {
    let epoch = storageEpoch
    let probe = probe
    let missing = await probing.run { () -> URL? in
      guard let folder = probe.folder() else { return nil }
      return probe.exists(folder) ? nil : folder
    }
    guard let missing, storageEpoch == epoch, !storageRecheck else { return }
    report(.storageUnavailable(missing.path))
  }

  func retryStorage() async {
    guard storageProblem != nil, !isRetryingStorage else { return }
    isRetryingStorage = true
    defer { isRetryingStorage = false }
    let epoch = storageEpoch
    let probe = probe
    let back = await probing.run { probe.folder().map(probe.exists) ?? false }
    guard back, storageEpoch == epoch else { return }
    do {
      try await probing.run { try probe.restart() }
      guard storageEpoch == epoch else { return }
      storageProblem = nil
    } catch let error as ThoughtsError {
      if case .storageUnavailable = error { return }
      tellRestartFailure(Self.message(for: error), epoch: epoch)
    } catch {
      tellRestartFailure(error.localizedDescription, epoch: epoch)
    }
  }

  private func tellRestartFailure(_ message: String, epoch: Int) {
    guard storageEpoch == epoch, toldRestartFailure != message else { return }
    toldRestartFailure = message
    tell(message)
  }

  func report(_ error: ThoughtsError) {
    if case .storageUnavailable = error {
      storageProblem = Self.message(for: error)
    } else {
      tell(Self.message(for: error))
    }
  }

  func panelDidHide() {
    isPanelShown = false
    hover.clear()
    pendingReveal = []
    isPreviewing = false
    isMenuOpen = false
    menuQuery = ""
    picker = nil
    labelMenu = nil
    nameField = nil
    feedbackTask?.cancel()
    feedbackTask = nil
    if feedback?.kind == .confirmation { feedback = nil }
  }

  private func armFeedbackEnd() {
    feedbackTask?.cancel()
    feedbackTask = nil
    guard isPanelShown, let current = feedback else { return }
    feedbackTask = Task { [weak self, feedbackDelay] in
      do { try await feedbackDelay(current.lifetime) } catch { return }
      guard let self, self.feedback?.id == current.id else { return }
      self.feedback = nil
    }
  }

  private func watchForStorage() {
    guard storageWatch == nil else { return }
    storageWatch = Task { [weak self, storageRetry] in
      while true {
        do { try await storageRetry() } catch { return }
        guard let self, self.storageProblem != nil else { return }
        await self.checkStorage()
      }
    }
  }

  private static func needsStorage(_ command: KeyCommand) -> Bool {
    switch command {
    case .edit, .saveEdit, .toggleDone, .copy, .cut, .copyPath, .preview, .openSource,
      .showInFinder,
      .delete, .clearDone, .actionsMenu, .menuRun, .deleteLabel:
      true
    default:
      false
    }
  }

  func dragProvider(for thought: Thought) -> NSItemProvider {
    if let storageProblem {
      tell(storageProblem)
      return NSItemProvider()
    }
    guard let provider = DragOut.provider(for: thought) else {
      tell(String(localized: "That image file isn't there anymore"))
      return NSItemProvider()
    }
    return provider
  }

  func receive(_ result: Result<IndexChanges, ThoughtsError>) {
    switch result {
    case .success(let changes): apply(changes)
    case .failure(let error): report(error)
    }
  }

  private func refreshMatches(reloading: Bool = false) {
    guard isSearching else {
      matches = nil
      earlierMatches = []
      imageExcerpts = [:]
      return
    }
    do {
      let ids = try index.search(searchText)
      let found = Set(ids.map(\.rawValue))
      earlierMatches = reloading ? earlierMatches.union(matches ?? []).subtracting(found) : []
      matches = found
      let shown = ids + earlierMatches.compactMap { ThoughtID(rawValue: $0) }
      imageExcerpts = Dictionary(
        uniqueKeysWithValues: try index.imageTextExcerpts(for: shown, query: searchText).map {
          ($0.key.rawValue, $0.value)
        })
    } catch let error as ThoughtsError {
      matches = []
      imageExcerpts = [:]
      report(error)
    } catch {
      matches = []
      imageExcerpts = [:]
      tell(error.localizedDescription)
    }
  }

  private func pruneSelection() {
    let names = Set((labelMenu == nil ? visible : entries).map(\.fileName))
    let kept = selection.filter { names.contains($0) }
    if kept != selection { selection = kept }
  }

  private static func range(from anchor: Int, to cursor: Int, in names: [String]) -> [String] {
    let step = cursor >= anchor ? 1 : -1
    return stride(from: anchor, through: cursor, by: step).map { names[$0] }
  }

  nonisolated static func message(for error: ThoughtsError) -> String {
    switch error {
    case .storageUnavailable:
      String(localized: "The thoughts folder isn't available. Choose it in Settings.")
    case .notFound:
      String(localized: "That thought isn't there anymore")
    case .ambiguous:
      String(localized: "More than one thought matches")
    case .changedOnDisk:
      String(localized: "That thought changed on disk")
    case .deletedOnDisk:
      String(localized: "That thought was deleted")
    case .folderNotEmpty:
      String(localized: "The folder isn't empty")
    case .clipboardChanged:
      String(localized: "The clipboard changed")
    case .noTrash:
      String(localized: "This drive has no Trash. Delete in Finder instead.")
    case .io(let detail):
      detail
    }
  }
}

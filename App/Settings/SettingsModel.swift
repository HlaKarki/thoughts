import AppKit
import Observation

@MainActor
@Observable
final class SettingsModel {
  let preferences: Preferences
  let home: URL
  private(set) var loginStatus: LoginStatus
  private(set) var storageFolder: URL
  private(set) var storageMissing = false
  private(set) var isMoving = false
  private(set) var screenshotFolder: URL
  private(set) var watchedFolderNote: String?
  private(set) var clipboardAccess: NSPasteboard.AccessBehavior
  private(set) var commandLine: CommandLineState
  private(set) var isInstallingCommandLine = false
  private(set) var copied: Agent?
  private(set) var openFailed: Agent?
  private(set) var missing: Set<Agent> = []
  private(set) var outdated: Set<Agent> = []
  private(set) var failures: [SettingsFailure] = []
  var isShown = false
  @ObservationIgnored private let services: SystemServices
  @ObservationIgnored private let login: LoginControl
  @ObservationIgnored private let storage: StorageMover
  @ObservationIgnored private let screenshots: ScreenshotLocation
  @ObservationIgnored private var screenshotsObserver: ScreenshotLocationObserver?
  @ObservationIgnored private let pasteboard: PasteboardWriter
  @ObservationIgnored private let adminShell: AdminShell
  @ObservationIgnored private let helper: URL
  let isTranslocated: Bool
  @ObservationIgnored private let serverName: String
  @ObservationIgnored private let version: String
  @ObservationIgnored private let bundleFolder: URL
  @ObservationIgnored private let searchFolders: [URL]
  @ObservationIgnored private var copyGeneration = 0
  @ObservationIgnored var onStorageRepointed: @MainActor () -> Void = {}
  @ObservationIgnored var hooks = FrontReturn.Hooks()
  @ObservationIgnored private let folderQueue = BlockingQueue("thoughts.settings.folders")
  @ObservationIgnored private let announce: @MainActor (String) -> Void

  init(
    preferences: Preferences,
    services: SystemServices,
    login: LoginControl,
    storage: StorageMover,
    pasteboard: PasteboardWriter,
    adminShell: AdminShell = .live,
    bundle: URL = Bundle.main.bundleURL,
    helper: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/thoughts"),
    serverName: String = AgentSetup.serverName(bundleIdentifier: Bundle.main.bundleIdentifier),
    version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
      as? String ?? "1.0.0",
    bundleFolder: URL = FileManager.default.temporaryDirectory.appendingPathComponent(
      "Thoughts", isDirectory: true),
    searchFolders: [URL] = CommandLineLink.searchFolders,
    screenshots: ScreenshotLocation = ScreenshotLocation(),
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    announce: @escaping @MainActor (String) -> Void = LabelAnnouncement.post
  ) {
    self.preferences = preferences
    self.services = services
    self.login = login
    self.storage = storage
    self.screenshots = screenshots
    self.pasteboard = pasteboard
    self.adminShell = adminShell
    self.helper = helper
    isTranslocated = AgentSetup.isTranslocated(bundle)
    self.serverName = serverName
    self.version = version
    self.bundleFolder = bundleFolder
    self.searchFolders = searchFolders
    self.home = home
    self.announce = announce
    loginStatus = login.status()
    storageFolder = (try? storage.current()) ?? home.appendingPathComponent("Thoughts")
    clipboardAccess = services.pasteboardAccess()
    commandLine = CommandLineLink.state(
      helper: helper, commandName: serverName, searchFolders: searchFolders)
    screenshotFolder = screenshots.folder
    storageMissing = !storage.exists(storageFolder)
    readAgents()
    screenshotsObserver = screenshots.observe { [weak self] in self?.readScreenshotFolder() }
  }

  var storageText: String { PathText.abbreviated(storageFolder, home: home) }

  var loginIsOn: Bool { loginStatus != .off }

  func refresh() {
    openFailed = nil
    watchedFolderNote = nil
    reread()
  }

  func reread() {
    loginStatus = login.status()
    clipboardAccess = services.pasteboardAccess()
    commandLine = CommandLineLink.state(
      helper: helper, commandName: serverName, searchFolders: searchFolders)
    readScreenshotFolder()
    readAgents()
    if !isMoving { readStorage() }
  }

  private func readScreenshotFolder() {
    screenshotFolder = screenshots.folder
  }

  func refreshAgents() {
    openFailed = nil
    readAgents()
  }

  private var catalog: [AgentSetup] {
    AgentSetup.setups(helper: helper, serverName: serverName, version: version)
  }

  private func readAgents() {
    var missing = Set<Agent>()
    var outdated = Set<Agent>()
    for setup in catalog {
      let agent = setup.agent
      let app = agent.bundleIdentifier.flatMap { services.application($0) }
      if agent.bundleIdentifier != nil, app == nil { missing.insert(agent) }
      if case .open(let url) = setup.action, !services.appHandles(url) { missing.insert(agent) }
      if let app, let floor = agent.minimumVersion, let found = AppVersion.read(app),
        AppVersion.isBefore(found, floor)
      {
        outdated.insert(agent)
      }
    }
    self.missing = missing
    self.outdated = outdated
  }

  var setups: [AgentSetup] {
    guard !isTranslocated else { return [] }
    let rows = catalog.filter { $0.agent != .other }
    return rows.filter { !missing.contains($0.agent) } + rows.filter { missing.contains($0.agent) }
      + catalog.filter { $0.agent == .other }
  }

  var folderIsOutOfDuetReach: Bool {
    let library = home.appendingPathComponent("Library", isDirectory: true)
      .resolvingSymlinksInPath().standardized.path
    let folder = storageFolder.resolvingSymlinksInPath().standardized.path
    return folder == library || folder.hasPrefix(library + "/")
  }

  func copySetup(_ setup: AgentSetup) {
    guard case .copy(let text) = setup.action else { return }
    copy(text, for: setup.agent)
  }

  func copyStoragePath() {
    copy(storageFolder.path, for: .claudeDuet)
  }

  private func copy(_ text: String, for agent: Agent) {
    pasteboard.write(text: text)
    copyGeneration += 1
    let generation = copyGeneration
    copied = agent
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      guard let self, copyGeneration == generation else { return }
      copied = nil
    }
  }

  func openSetup(_ setup: AgentSetup) {
    guard case .open(let url) = setup.action else { return }
    openFailed = services.open(url) ? nil : setup.agent
  }

  func installSetup(_ setup: AgentSetup) async {
    guard case .install(let bundle) = setup.action,
      let app = setup.agent.bundleIdentifier.flatMap({ services.application($0) })
    else {
      openFailed = setup.agent
      return
    }
    let file = bundleFolder.appendingPathComponent(bundle.fileName)
    do {
      try FileManager.default.createDirectory(at: bundleFolder, withIntermediateDirectories: true)
      try bundle.archive.write(to: file, options: .atomic)
    } catch {
      openFailed = setup.agent
      return
    }
    openFailed = await services.openFile(file, app) ? nil : setup.agent
  }

  func installCommandLine() async {
    guard !isInstallingCommandLine else { return }
    isInstallingCommandLine = true
    defer { isInstallingCommandLine = false }
    let done = hooks.read()
    defer { done() }
    forgetFailures(.commandLine)
    do {
      try await CommandLineLink.install(helper: helper, commandName: serverName, shell: adminShell)
    } catch is AdminShell.Cancelled {
    } catch let failure as AdminShell.Failed {
      report(.commandLine, failure.message)
    } catch {
      report(.commandLine, error.localizedDescription)
    }
    commandLine = CommandLineLink.state(
      helper: helper, commandName: serverName, searchFolders: searchFolders)
  }

  private func readStorage() {
    storageFolder = (try? storage.current()) ?? storageFolder
    storageMissing = !storage.exists(storageFolder)
  }

  func setLogin(_ enabled: Bool) {
    forgetFailures(.login)
    let change = Result { try login.set(enabled) }
    loginStatus = login.status()
    let rowAsksForApproval = enabled && loginStatus == .requiresApproval
    if case .failure(let error) = change, !rowAsksForApproval {
      report(.login, error.localizedDescription)
    }
  }

  func openLoginSettings() {
    hooks.openedSystemSettings()
    login.openSettings()
  }

  func openClipboardSettings() {
    hooks.openedSystemSettings()
    _ = services.open(SystemServices.pasteboardPane)
  }

  func showStorageInFinder() {
    services.reveal(storageFolder)
  }

  func addWatchedFolder() async {
    let message = String(localized: "Choose a folder to watch for new images")
    guard let folder = await services.chooseFolder(message, screenshotFolder) else { return }
    watchedFolderNote = noteWhenWatched(folder)
    if let watchedFolderNote {
      announce(watchedFolderNote)
      return
    }
    preferences.watchedFolders.append(folder)
    guard preferences.offersEnabled else { return }
    let read = services.readFolder
    let done = hooks.read()
    await folderQueue.run { read(folder) }
    done()
  }

  func removeWatchedFolder(_ folder: URL) {
    guard isAdded(folder) else { return }
    preferences.watchedFolders.removeAll { Self.same($0, folder) }
    watchedFolderNote = nil
  }

  private func noteWhenWatched(_ folder: URL) -> String? {
    if Self.same(folder, screenshotFolder) {
      return String(localized: "Screenshots are already watched")
    }
    return isAdded(folder) ? String(localized: "That folder is already watched") : nil
  }

  private func isAdded(_ folder: URL) -> Bool {
    preferences.watchedFolders.contains { Self.same($0, folder) }
  }

  func moveStorage() async {
    guard !isMoving else { return }
    let message = String(localized: "Choose a new folder for your thoughts")
    guard let target = await services.chooseFolder(message, storageFolder) else { return }
    isMoving = true
    defer { isMoving = false }
    let done = hooks.read()
    defer { done() }
    forgetFailures(.move, .folderChange)
    readStorage()
    let before = storageFolder
    let wasMissing = storageMissing
    do {
      storageFolder = try await storage.perform(to: target)
      storageMissing = !storage.exists(storageFolder)
      onStorageRepointed()
    } catch {
      readStorage()
      let changed = !Self.same(storageFolder, before)
      report(changed || wasMissing ? .folderChange : .move, StorageMover.message(for: error))
      if changed { onStorageRepointed() }
    }
  }

  func failureToShow(sheetIsOpen: Bool) -> SettingsFailure? {
    isShown && !sheetIsOpen ? failures.first : nil
  }

  func dismissFailure() {
    failures = Array(failures.dropFirst())
  }

  private func report(_ kind: SettingsFailure.Kind, _ message: String) {
    failures.append(SettingsFailure(kind: kind, message: message))
  }

  private func forgetFailures(_ kinds: SettingsFailure.Kind...) {
    failures.removeAll { kinds.contains($0.kind) }
  }

  static func same(_ first: URL, _ second: URL) -> Bool {
    first.standardized.path == second.standardized.path
  }
}

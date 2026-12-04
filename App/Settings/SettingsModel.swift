import AppKit
import Observation

@MainActor
@Observable
final class SettingsModel {
  let preferences: Preferences
  let home: URL
  private(set) var loginStatus: LoginStatus
  private(set) var loginError: String?
  private(set) var storageFolder: URL
  private(set) var storageError: String?
  private(set) var storageMissing = false
  private(set) var isMoving = false
  private(set) var watchedFolderNote: String?
  private(set) var clipboardAccess: NSPasteboard.AccessBehavior
  private(set) var commandLine: CommandLineState
  private(set) var commandLineError: String?
  private(set) var isInstallingCommandLine = false
  private(set) var copied: Agent?
  private(set) var openFailed: Agent?
  private(set) var openable: Set<Agent> = []
  var selectedFolder: URL?
  @ObservationIgnored private let services: SystemServices
  @ObservationIgnored private let login: LoginControl
  @ObservationIgnored private let storage: StorageMover
  @ObservationIgnored private let screenshots: ScreenshotLocation
  @ObservationIgnored private let pasteboard: PasteboardWriter
  @ObservationIgnored private let adminShell: AdminShell
  @ObservationIgnored private let helper: URL
  let isTranslocated: Bool
  @ObservationIgnored private let serverName: String
  @ObservationIgnored private let searchFolders: [URL]
  @ObservationIgnored private var copyGeneration = 0
  @ObservationIgnored var onStorageRepointed: @MainActor () -> Void = {}
  @ObservationIgnored var hooks = FrontReturn.Hooks()
  @ObservationIgnored private let folderQueue = BlockingQueue("thoughts.settings.folders")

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
    searchFolders: [URL] = CommandLineLink.searchFolders,
    screenshots: ScreenshotLocation = ScreenshotLocation(),
    home: URL = FileManager.default.homeDirectoryForCurrentUser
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
    self.searchFolders = searchFolders
    self.home = home
    loginStatus = login.status()
    storageFolder = (try? storage.current()) ?? home.appendingPathComponent("Thoughts")
    clipboardAccess = services.pasteboardAccess()
    commandLine = CommandLineLink.state(
      helper: helper, commandName: serverName, searchFolders: searchFolders)
    storageMissing = !storage.exists(storageFolder)
    readOpenable()
  }

  var storageText: String { PathText.abbreviated(storageFolder, home: home) }

  var screenshotFolder: URL { screenshots.folder }

  var loginIsOn: Bool { loginStatus != .off }

  var removableSelection: URL? {
    guard let selected = selectedFolder else { return nil }
    return preferences.watchedFolders.first { Self.same($0, selected) }
  }

  func refresh() {
    loginStatus = login.status()
    clipboardAccess = services.pasteboardAccess()
    commandLine = CommandLineLink.state(
      helper: helper, commandName: serverName, searchFolders: searchFolders)
    commandLineError = nil
    openFailed = nil
    readOpenable()
    readStorage()
  }

  private func readOpenable() {
    openable = Set(
      setups.compactMap { setup in
        guard case .open(let url) = setup.action, services.appHandles(url) else { return nil }
        return setup.agent
      })
  }

  var setups: [AgentSetup] {
    isTranslocated ? [] : AgentSetup.setups(helper: helper, serverName: serverName)
  }

  func copySetup(_ setup: AgentSetup) {
    guard case .copy(let text) = setup.action else { return }
    pasteboard.write(text: text)
    copyGeneration += 1
    let generation = copyGeneration
    copied = setup.agent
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

  func installCommandLine() async {
    guard !isInstallingCommandLine else { return }
    isInstallingCommandLine = true
    defer { isInstallingCommandLine = false }
    do {
      try await CommandLineLink.install(helper: helper, commandName: serverName, shell: adminShell)
      commandLineError = nil
    } catch is AdminShell.Cancelled {
      commandLineError = nil
    } catch let failure as AdminShell.Failed {
      commandLineError = failure.message
    } catch {
      commandLineError = error.localizedDescription
    }
    commandLine = CommandLineLink.state(
      helper: helper, commandName: serverName, searchFolders: searchFolders)
  }

  private func readStorage() {
    storageFolder = (try? storage.current()) ?? storageFolder
    storageMissing = !storage.exists(storageFolder)
  }

  func setLogin(_ enabled: Bool) {
    do {
      try login.set(enabled)
      loginError = nil
    } catch {
      loginError = error.localizedDescription
    }
    loginStatus = login.status()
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
    let known = [screenshotFolder] + preferences.watchedFolders
    if let existing = known.first(where: { Self.same($0, folder) }) {
      if Self.same(existing, screenshotFolder) {
        watchedFolderNote = String(localized: "Screenshots are already watched")
      } else {
        watchedFolderNote = String(localized: "That folder is already watched")
        selectedFolder = existing
      }
      return
    }
    watchedFolderNote = nil
    preferences.watchedFolders.append(folder)
    selectedFolder = folder
    guard preferences.offersEnabled else { return }
    let read = services.readFolder
    let done = hooks.read()
    await folderQueue.run { read(folder) }
    done()
  }

  func removeSelectedFolder() {
    guard let target = removableSelection else { return }
    preferences.watchedFolders.removeAll { Self.same($0, target) }
    selectedFolder = nil
    watchedFolderNote = nil
  }

  func moveStorage() async {
    guard !isMoving else { return }
    let message = String(localized: "Choose a new folder for your thoughts")
    guard let target = await services.chooseFolder(message, storageFolder) else { return }
    isMoving = true
    defer { isMoving = false }
    let done = hooks.read()
    defer { done() }
    do {
      storageFolder = try await storage.perform(to: target)
      storageError = nil
      storageMissing = !storage.exists(storageFolder)
      onStorageRepointed()
    } catch {
      readStorage()
      storageError = StorageMover.message(for: error)
    }
  }

  static func same(_ first: URL, _ second: URL) -> Bool {
    first.standardized.path == second.standardized.path
  }
}

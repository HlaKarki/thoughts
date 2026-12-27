import AppKit
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct SettingsFailureTests {
  struct Refused: LocalizedError {
    let errorDescription: String?
  }

  private func settings(
    login: FakeLogin = FakeLogin(), mover: StorageMover = SettingsFixtures.mover(),
    picks: [String] = [], shell: AdminShell = AdminShell { _ in }
  ) throws -> SettingsModel {
    let system = FakeSystem()
    system.picks = picks.map { URL(fileURLWithPath: $0, isDirectory: true) }
    return try SettingsFixtures.settings(
      system: system, preferences: SettingsFixtures.preferences(), login: login, mover: mover,
      adminShell: shell)
  }

  @Test func aFailedLoginChangeSaysWhatFailedAndWhy() throws {
    let login = FakeLogin()
    login.failure = Refused(errorDescription: "Operation not permitted")
    let model = try settings(login: login)
    model.setLogin(true)
    #expect(model.failures.map(\.title) == ["Couldn't change Open at login"])
    #expect(model.failures.map(\.message) == ["Operation not permitted"])
  }

  @Test(arguments: zip([true, false], [[], ["Operation not permitted"]]))
  func whileMacOSWaitsForApprovalOnlyAFailedTurnOffShowsAnAlert(
    enabled: Bool, messages: [String]
  ) throws {
    let login = FakeLogin()
    login.failure = Refused(errorDescription: "Operation not permitted")
    login.status = .requiresApproval
    let model = try settings(login: login)
    model.setLogin(enabled)
    #expect(model.failures.map(\.message) == messages)
    #expect(model.loginStatus == .requiresApproval)
  }

  @Test func aFailedInstallSaysWhatFailedAndWhy() async throws {
    let model = try settings(
      shell: AdminShell { _ in throw AdminShell.Failed(message: "Permission denied") })
    await model.installCommandLine()
    #expect(model.failures.map(\.title) == ["Couldn't install the thoughts command"])
    #expect(model.failures.map(\.message) == ["Permission denied"])
  }

  @Test func aRefusedMoveKeepsTheFolderAndNamesTheFilesInTheWay() async throws {
    let mover = StorageMover(
      current: { URL(fileURLWithPath: "/example/home/Thoughts") },
      stop: {},
      apply: { _ in throw ThoughtsError.folderNotEmpty(["a.txt", "b.txt"]) },
      relocate: { _ in },
      restart: {})
    let model = try settings(mover: mover, picks: ["/example/home/Busy"])
    var repointed = 0
    model.onStorageRepointed = { repointed += 1 }
    await model.moveStorage()
    #expect(model.storageText == "~/Thoughts")
    #expect(model.failures.map(\.title) == ["Couldn't move your thoughts"])
    #expect(model.failures.map(\.message) == ["These files are in the way: a.txt, b.txt"])
    #expect(repointed == 0)
  }

  @Test func aMoveThatFailsAfterTheFolderChangedStillTellsTheRestOfTheApp() async throws {
    let folder = StorageMoverTests.Folder(URL(fileURLWithPath: "/example/home/Thoughts"))
    let mover = StorageMover(
      current: { folder.url },
      stop: {},
      apply: { folder.url = $0 },
      relocate: { _ in throw Refused(errorDescription: "The index is locked") },
      restart: {})
    let model = try settings(mover: mover, picks: ["/example/home/Notes"])
    var told: [String] = []
    model.onStorageRepointed = { [unowned model] in told.append(model.storageText) }
    await model.moveStorage()
    #expect(told == ["~/Notes"])
    #expect(model.failures.map(\.title) == ["Couldn't finish changing the folder"])
    #expect(model.failures.map(\.message) == ["The index is locked"])
  }

  @Test func aMissingFolderThatCannotBeRepointedIsNotCalledAMove() async throws {
    let mover = StorageMover(
      current: { URL(fileURLWithPath: "/example/home/Thoughts") },
      stop: {},
      apply: { _ in },
      relocate: { _ in },
      restart: {},
      exists: { _ in false },
      point: { _ in throw Refused(errorDescription: "The settings file is locked") })
    let model = try settings(mover: mover, picks: ["/example/home/Notes"])
    var repointed = 0
    model.onStorageRepointed = { repointed += 1 }
    await model.moveStorage()
    #expect(model.failures.map(\.title) == ["Couldn't finish changing the folder"])
    #expect(repointed == 0)
  }

  @Test func theSameActionFailingAgainKeepsOnlyTheLastReason() throws {
    let login = FakeLogin()
    let model = try settings(login: login)
    login.failure = Refused(errorDescription: "First reason")
    model.setLogin(true)
    login.failure = Refused(errorDescription: "Second reason")
    model.setLogin(true)
    #expect(model.failures.map(\.message) == ["Second reason"])
  }

  @Test(arguments: [SettingsFailure.Kind.move, .folderChange])
  func aMoveThatWorksTakesBackTheFailureBeforeIt(_ kind: SettingsFailure.Kind) async throws {
    let folder = StorageMoverTests.Folder(URL(fileURLWithPath: "/example/home/Thoughts"))
    let fails = Flag(true)
    let mover = StorageMover(
      current: { folder.url },
      stop: {},
      apply: {
        if kind == .folderChange || !fails.value { folder.url = $0 }
        if fails.value { throw Refused(errorDescription: "The disk is full") }
      },
      relocate: { _ in },
      restart: {})
    let model = try settings(mover: mover, picks: ["/example/home/Notes", "/example/home/Ideas"])
    await model.moveStorage()
    #expect(model.failures.map(\.kind) == [kind])
    fails.value = false
    await model.moveStorage()
    #expect(model.storageText == "~/Ideas")
    #expect(model.failures.isEmpty)
  }

  @Test func waitingFailuresShowOneAfterTheOther() async throws {
    let login = FakeLogin()
    login.failure = Refused(errorDescription: "Operation not permitted")
    let model = try settings(
      login: login, shell: AdminShell { _ in throw AdminShell.Failed(message: "Permission denied") }
    )
    model.isShown = true
    model.setLogin(true)
    await model.installCommandLine()
    #expect(model.failureToShow(sheetIsOpen: false)?.kind == .login)
    model.dismissFailure()
    #expect(model.failureToShow(sheetIsOpen: false)?.kind == .commandLine)
    model.dismissFailure()
    #expect(model.failureToShow(sheetIsOpen: false) == nil)
    model.dismissFailure()
    #expect(model.failures.isEmpty)
  }

  @Test func aFailureWaitsWhileSettingsIsClosedOrTheSheetIsOpen() throws {
    let login = FakeLogin()
    login.failure = Refused(errorDescription: "Operation not permitted")
    let model = try settings(login: login)
    model.setLogin(true)
    #expect(model.failureToShow(sheetIsOpen: false) == nil)
    model.isShown = true
    #expect(model.failureToShow(sheetIsOpen: true) == nil)
    #expect(model.failureToShow(sheetIsOpen: false)?.message == "Operation not permitted")
  }

  @Test func settingsCountsAsShownUntilItsOwnWindowCloses() throws {
    let fronting = WindowFrontTests.Fronting()
    let center = NotificationCenter()
    let model = try settings()
    let controller = SettingsWindowController(front: fronting.front, notifications: center) {
      model
    }
    #expect(!model.isShown)
    controller.show()
    #expect(model.isShown)
    center.post(name: NSWindow.willCloseNotification, object: NSWindow())
    #expect(model.isShown)
    center.post(name: NSWindow.willCloseNotification, object: try #require(fronting.windows.first))
    #expect(!model.isShown)
    controller.show()
    #expect(model.isShown)
  }
}

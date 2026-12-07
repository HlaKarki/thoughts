import AppKit
import Sparkle

@MainActor
final class Updater: NSObject {
  let item: UpdateMenuItem
  let windows: UpdateWindows
  private var controller: SPUStandardUpdaterController?

  init(
    item: UpdateMenuItem = UpdateMenuItem(),
    windows: UpdateWindows = UpdateWindows(belongsToUpdater: Updater.isSparkleWindow),
    starting: Bool = true
  ) {
    self.item = item
    self.windows = windows
    super.init()
    controller = SPUStandardUpdaterController(
      startingUpdater: starting, updaterDelegate: nil, userDriverDelegate: self)
  }

  func checkForUpdates() {
    windows.userAsked()
    controller?.checkForUpdates(nil)
  }

  static func isSparkleWindow(_ window: NSWindow) -> Bool {
    if NSApp.modalWindow === window { return true }
    guard let controller = window.windowController else { return false }
    return Bundle(for: type(of: controller)) == Bundle(for: SPUStandardUpdaterController.self)
  }
}

extension Updater: @preconcurrency SPUStandardUserDriverDelegate {
  var supportsGentleScheduledUpdateReminders: Bool { true }

  func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool {
    false
  }

  func standardUserDriverWillHandleShowingUpdate(
    _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
  ) {
    item.updateWillShow(handledBySparkle: handleShowingUpdate)
  }

  func standardUserDriverWillFinishUpdateSession() {
    item.sessionWillFinish()
    windows.sessionEnded()
  }
}

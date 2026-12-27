import AppKit

@main
@MainActor
enum ThoughtsMain {
  static func main() {
    let delegate = AppDelegate()
    let app = ThoughtsApplication.shared
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}

final class ThoughtsApplication: NSApplication {
  override func sendEvent(_ event: NSEvent) {
    guard !ShortcutRecorder.tabOut(with: event) else { return }
    super.sendEvent(event)
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private var state: AppState?
  private var appMenu: AppMenu?
  private var launchURLs: [URL] = []

  static var runsUnderTests: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
      || NSClassFromString("XCTestCase") != nil
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard !Self.runsUnderTests else { return }
    do {
      let state = try AppState()
      self.state = state
      let appMenu = AppMenu(shared: state.shared)
      self.appMenu = appMenu
      appMenu.install()
      let kind = LaunchKind.current(openedURLs: !launchURLs.isEmpty)
      switch LaunchAction.decide(firstRunDone: state.preferences.firstRunDone, kind: kind) {
      case .firstRun: state.firstRun.show()
      case .showPanel: state.panel.show()
      case .nothing: break
      }
      state.urls.handle(launchURLs)
      launchURLs = []
    } catch {
      LaunchFailure.show(LaunchFailure.alert(for: error))
      NSApp.terminate(nil)
    }
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    guard let state else {
      launchURLs += urls
      return
    }
    state.urls.handle(urls)
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    state?.entry.reopen()
    return true
  }

  func applicationWillTerminate(_ notification: Notification) {
    state?.stop()
  }
}

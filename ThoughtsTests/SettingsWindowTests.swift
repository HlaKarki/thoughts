import AppKit
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct SettingsWindowTests {
  struct Fit: CustomTestStringConvertible, Sendable {
    let testDescription: String
    let frame: CGRect
    let contentHeight: CGFloat
    let wanted: CGRect
  }

  nonisolated static let visible = CGRect(x: 100, y: 50, width: 1280, height: 950)

  nonisolated static let fits = [
    Fit(
      testDescription: "grows down from its top edge",
      frame: CGRect(x: 300, y: 300, width: 520, height: 600), contentHeight: 700,
      wanted: CGRect(x: 300, y: 168, width: 520, height: 732)),
    Fit(
      testDescription: "shrinks up to its top edge",
      frame: CGRect(x: 300, y: 100, width: 520, height: 800), contentHeight: 500,
      wanted: CGRect(x: 300, y: 368, width: 520, height: 532)),
    Fit(
      testDescription: "moves up when it would pass the bottom",
      frame: CGRect(x: 300, y: 300, width: 520, height: 600), contentHeight: 886,
      wanted: CGRect(x: 300, y: 50, width: 520, height: 918)),
    Fit(
      testDescription: "is never taller than the display",
      frame: CGRect(x: 300, y: 300, width: 520, height: 600), contentHeight: 1200,
      wanted: CGRect(x: 300, y: 50, width: 520, height: 950)),
    Fit(
      testDescription: "comes down from above the top",
      frame: CGRect(x: 300, y: 500, width: 520, height: 600), contentHeight: 568,
      wanted: CGRect(x: 300, y: 400, width: 520, height: 600)),
    Fit(
      testDescription: "comes back from past the right edge",
      frame: CGRect(x: 1200, y: 300, width: 520, height: 600), contentHeight: 568,
      wanted: CGRect(x: 860, y: 300, width: 520, height: 600)),
    Fit(
      testDescription: "comes back from past the left edge",
      frame: CGRect(x: -200, y: 300, width: 520, height: 600), contentHeight: 568,
      wanted: CGRect(x: 100, y: 300, width: 520, height: 600)),
    Fit(
      testDescription: "rounds up, so part of a point never has to scroll",
      frame: CGRect(x: 300, y: 400, width: 520, height: 500), contentHeight: 567.3,
      wanted: CGRect(x: 300, y: 300, width: 520, height: 600)),
  ]

  @Test(arguments: fits)
  func theWindowFitsItsPageInsideTheDisplay(_ fit: Fit) {
    #expect(
      SettingsWindowFrame.fitting(
        frame: fit.frame, contentHeight: fit.contentHeight, titleBar: 32, visible: Self.visible)
        == fit.wanted)
  }

  static let shortDisplay: ScreenFrames = (
    CGRect(x: 0, y: 0, width: 1280, height: 800), CGRect(x: 0, y: 70, width: 1280, height: 696)
  )

  @MainActor
  final class Rig {
    let fronting = WindowFrontTests.Fronting()
    let center = NotificationCenter()
    let system = FakeSystem()
    let preferences: Preferences
    let model: SettingsModel
    var screens: [ScreenFrames]
    private(set) lazy var controller = SettingsWindowController(
      front: fronting.front, notifications: center, screens: { [unowned self] in screens },
      makeModel: { [model] in model })

    init(screens: [ScreenFrames]) throws {
      self.screens = screens
      preferences = try SettingsFixtures.preferences()
      preferences.watchedFolders = [SettingsFixtures.home.appendingPathComponent("Pictures/Shots")]
      model = try SettingsFixtures.settings(system: system, preferences: preferences)
    }

    func shownWindow() throws -> NSWindow {
      controller.show()
      return try #require(fronting.windows.last)
    }

    func drag(_ window: NSWindow, to corner: CGPoint) {
      window.setFrameTopLeftPoint(corner)
      center.post(name: NSWindow.didMoveNotification, object: window)
      window.layoutIfNeeded()
    }

    func anotherWindowTakesTheKeyboard(from window: NSWindow) async -> Bool {
      post(NSWindow.didResignKeyNotification, window)
      return await PanelHarness.waitUntil { window.firstResponder === window }
    }

    func theKeyboardComesBack(to window: NSWindow) async {
      post(NSWindow.didBecomeKeyNotification, window)
      await Task {}.value
    }

    func aFolderPanelOpensAndCloses(over window: NSWindow) async {
      post(NSWindow.didResignKeyNotification, window)
      await theKeyboardComesBack(to: window)
    }

    private func post(_ name: Notification.Name, _ window: NSWindow) {
      for center in [center, .default] { center.post(name: name, object: window) }
    }
  }

  @Test func theWindowOpensAsTallAsItsPageAndGrowsWithIt() async throws {
    let displays = CrossDisplayTests.aWideDisplayBesideALowerLaptop()
    let rig = try Rig(screens: displays)
    let window = try rig.shownWindow()
    #expect(window.contentLayoutRect.size == CGSize(width: 520, height: 886))
    let top = displays[0].visible.maxY - 100
    window.setFrameTopLeftPoint(CGPoint(x: displays[0].visible.minX + 200, y: top))
    rig.preferences.captureMethod = .shortcut
    let grew = await PanelHarness.waitUntil {
      window.layoutIfNeeded()
      return window.contentLayoutRect.height == 931
    }
    #expect(grew, "the page is \(window.contentLayoutRect.height) pt tall")
    #expect(window.frame.maxY == top)
  }

  @Test func onAShortDisplayTheWindowFillsItAndThePageScrolls() throws {
    let window = try Rig(screens: [Self.shortDisplay]).shownWindow()
    #expect(window.frame.minY == 70)
    #expect(window.frame.height == 696)
    let scroller = try #require(Self.scroller(in: window))
    #expect(scroller.documentView?.frame.height == 886)
  }

  @Test func thePageScrollsToAFocusedControlOnlyWhenItIsCutOff() throws {
    let rig = try Rig(screens: [Self.shortDisplay])
    defer { withExtendedLifetime(rig) {} }
    let window = try rig.shownWindow()
    let scroller = try #require(Self.scroller(in: window))
    let page = try #require(scroller.documentView)
    func place(_ view: NSView) -> CGRect { view.convert(view.bounds, to: page) }
    let summonKey = try #require(PanelHarness.views(of: NSSearchField.self, in: page).first)
    let openAtLogin = try #require(Self.openAtLogin(in: scroller))
    #expect(!scroller.documentVisibleRect.contains(place(openAtLogin)))
    window.makeFirstResponder(openAtLogin)
    #expect(scroller.documentVisibleRect.contains(place(openAtLogin).insetBy(dx: 0, dy: -44)))
    #expect(!scroller.documentVisibleRect.contains(place(summonKey)))
    window.makeFirstResponder(summonKey)
    #expect(scroller.documentVisibleRect.minY == 0)
    window.makeFirstResponder(nil)
    let nearTheEdge = place(summonKey).minY - 10
    scroller.contentView.scroll(to: CGPoint(x: 0, y: nearTheEdge))
    window.makeFirstResponder(summonKey)
    #expect(scroller.documentVisibleRect.minY == nearTheEdge)
    window.makeFirstResponder(nil)
  }

  @Test func theFocusComesBackWithTheKeyboardAndThePageStaysWhereItWas() async throws {
    let rig = try Rig(screens: [Self.shortDisplay])
    let window = try rig.shownWindow()
    let scroller = try #require(Self.scroller(in: window))
    let openAtLogin = try #require(Self.openAtLogin(in: scroller))
    window.makeFirstResponder(openAtLogin)
    #expect(await rig.anotherWindowTakesTheKeyboard(from: window))
    scroller.contentView.scroll(to: .zero)
    await rig.theKeyboardComesBack(to: window)
    #expect(window.firstResponder === openAtLogin)
    #expect(scroller.documentVisibleRect.minY == 0)
    #expect(await rig.anotherWindowTakesTheKeyboard(from: window))
    let offers = try #require(PanelHarness.views(of: NSSwitch.self, in: scroller).first)
    window.makeFirstResponder(offers)
    await rig.theKeyboardComesBack(to: window)
    #expect(window.firstResponder === offers)
  }

  @Test func theFocusComesBackAfterAFolderPanelThatHeldTheMainThread() async throws {
    let rig = try Rig(screens: [Self.shortDisplay])
    let window = try rig.shownWindow()
    let scroller = try #require(Self.scroller(in: window))
    let openAtLogin = try #require(Self.openAtLogin(in: scroller))
    window.makeFirstResponder(openAtLogin)
    await rig.aFolderPanelOpensAndCloses(over: window)
    #expect(window.firstResponder === openAtLogin)
  }

  @Test func theFocusStaysAwayFromAShortcutFieldAndAfterSettingsWasClosed() async throws {
    let rig = try Rig(screens: [Self.shortDisplay])
    let window = try rig.shownWindow()
    let scroller = try #require(Self.scroller(in: window))
    let summonKey = try #require(PanelHarness.views(of: NSSearchField.self, in: scroller).first)
    window.makeFirstResponder(summonKey)
    #expect(await rig.anotherWindowTakesTheKeyboard(from: window))
    await rig.theKeyboardComesBack(to: window)
    #expect(window.firstResponder === window)
    window.makeFirstResponder(try #require(Self.openAtLogin(in: scroller)))
    #expect(await rig.anotherWindowTakesTheKeyboard(from: window))
    rig.fronting.shown = false
    _ = try rig.shownWindow()
    await rig.theKeyboardComesBack(to: window)
    #expect(window.firstResponder === window)
  }

  @Test func openingSettingsAgainFitsTheDisplayThatIsThereNow() throws {
    let rig = try Rig(screens: [CrossDisplayTests.aWideDisplayBesideALowerLaptop()[0]])
    let window = try rig.shownWindow()
    let opened = window.frame
    rig.screens = []
    #expect(try rig.shownWindow().frame == opened)
    rig.screens = [Self.shortDisplay]
    #expect(try rig.shownWindow() === window)
    #expect(Self.shortDisplay.visible.contains(window.frame))
    #expect(window.frame.height == 696)
  }

  private static func aTallDisplayBesideAShortOne() -> (tall: ScreenFrames, short: ScreenFrames) {
    let tall = CrossDisplayTests.aWideDisplayBesideALowerLaptop()[0]
    let toItsRight = CGVector(dx: tall.frame.maxX, dy: tall.frame.minY)
    return (
      tall,
      (
        shortDisplay.frame.offsetBy(dx: toItsRight.dx, dy: toItsRight.dy),
        shortDisplay.visible.offsetBy(dx: toItsRight.dx, dy: toItsRight.dy)
      )
    )
  }

  @Test func aWindowDraggedToAShorterDisplayLosesHeightThereButNotItsPlace() throws {
    let displays = Self.aTallDisplayBesideAShortOne()
    let rig = try Rig(screens: [displays.tall, displays.short])
    let window = try rig.shownWindow()
    #expect(window.frame.height == 918)
    let stops: [(ScreenFrames, CGFloat)] = [(displays.short, 696), (displays.tall, 918)]
    for (display, height) in stops {
      let corner = CGPoint(x: display.visible.minX + 200, y: display.visible.maxY - 100)
      rig.drag(window, to: corner)
      #expect(window.frame.height == height)
      #expect(CGPoint(x: window.frame.minX, y: window.frame.maxY) == corner)
    }
  }

  @Test func aWindowBetweenTwoDisplaysKeepsTheHeightOfTheOneWithItsTitleBar() throws {
    let displays = Self.aTallDisplayBesideAShortOne()
    let rig = try Rig(screens: [displays.tall, displays.short])
    let window = try rig.shownWindow()
    let mostlyOverTheShortOne = CGPoint(
      x: displays.tall.frame.maxX - 130, y: displays.short.frame.maxY + 500)
    let heights = (1...4).map { _ in
      rig.drag(window, to: mostlyOverTheShortOne)
      return window.frame.height
    }
    #expect(heights == [918, 918, 918, 918])
  }

  @Test func theOpenWindowFitsAgainWhenTheDisplaysChange() throws {
    let rig = try Rig(screens: [CrossDisplayTests.aWideDisplayBesideALowerLaptop()[0]])
    let window = try rig.shownWindow()
    #expect(window.frame.height == 918)
    rig.screens = [Self.shortDisplay]
    rig.center.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    window.layoutIfNeeded()
    #expect(Self.shortDisplay.visible.contains(window.frame))
    #expect(window.frame.height == 696)
  }

  @Test func aScrollBarThatAlwaysShowsMovesNoControl() async throws {
    let window = try Rig(screens: [Self.shortDisplay]).shownWindow()
    let scroller = try #require(Self.scroller(in: window))
    let field = try #require(
      PanelHarness.views(of: NSSearchField.self, in: scroller).first)
    func edge() -> CGFloat { field.convert(field.bounds, to: nil).maxX }
    scroller.scrollerStyle = .overlay
    window.layoutIfNeeded()
    #expect(scroller.contentView.frame.width == 520)
    #expect(edge() == 486)
    scroller.scrollerStyle = .legacy
    let narrowed = await PanelHarness.waitUntil {
      window.layoutIfNeeded()
      return scroller.contentView.frame.width < 520
    }
    #expect(narrowed, "the scroll bar takes no room, so this checks nothing")
    window.layoutIfNeeded()
    #expect(edge() == 486)
  }

  @Test func comingBackToThoughtsReadsTheSystemAgainWhileSettingsIsOpen() throws {
    let rig = try Rig(screens: [Self.shortDisplay])
    rig.system.access = .ask
    _ = try rig.shownWindow()
    rig.system.access = .alwaysAllow
    rig.fronting.shown = false
    rig.center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
    #expect(rig.model.clipboardAccess == .ask)
    rig.fronting.shown = true
    rig.center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
    #expect(rig.model.clipboardAccess == .alwaysAllow)
  }

  private static func scroller(in window: NSWindow) -> NSScrollView? {
    window.contentView.flatMap { PanelHarness.views(of: NSScrollView.self, in: $0).first }
  }

  private static func openAtLogin(in scroller: NSScrollView) -> NSSwitch? {
    func top(_ view: NSView) -> CGFloat {
      view.convert(view.bounds, to: scroller.documentView).minY
    }
    return PanelHarness.views(of: NSSwitch.self, in: scroller).max { top($0) < top($1) }
  }
}

import AppKit
import SwiftUI
import Testing
import ThoughtsCore

@testable import Thoughts

@MainActor
@Suite(.serialized, .throwaway)
struct PreviewSizeTests {
  static let gap = PreviewWindowController.gap
  static let laptop = PreviewPlacementTests.offscreen(CGSize(width: 1728, height: 1117))

  nonisolated static let pictures = [
    CGSize(width: 764, height: 421), CGSize(width: 1728, height: 1117),
    CGSize(width: 2560, height: 1440), CGSize(width: 900, height: 9000),
    CGSize(width: 4000, height: 120), CGSize(width: 500, height: 400),
    CGSize(width: 800, height: 1500), CGSize(width: 1600, height: 900),
  ]

  static func placed(
    _ content: PreviewContent, _ size: PreviewSize, panel: CGRect, edge: PanelEdge = .right,
    in visible: CGRect
  ) -> PreviewPlacement {
    PreviewWindowController.placement(
      beside: panel, edge: edge, in: visible, size: size, content: content,
      height: PreviewPlacementTests.height)
  }

  @Test func aPictureWithRoomShowsAtItsRealSize() {
    let visible = Self.laptop.visible
    let panel = PanelController.frame(in: visible, edge: .right)
    let real = CGSize(width: 764, height: 421)
    let full = Self.placed(.picture(real), .full, panel: panel, in: visible)
    #expect(full.layout.picture == real)
    #expect(full.layout.mediaWidth == 764)
    #expect(full.layout.mediaHeight == 421)
    #expect(full.frame.maxX == panel.minX - Self.gap)
    #expect(full.switches)
  }

  @Test(arguments: PreviewSizeTests.pictures, [PanelEdge.right, .left])
  func theFullSizeStaysOnTheScreenAndOffThePanelAndIsNeverSmaller(
    _ real: CGSize, _ edge: PanelEdge
  ) throws {
    let sizes = PreviewPlacementTests.builtInSizes + [CGSize(width: 1100, height: 700)]
    for (size, dock) in sizes.flatMap({ size in [CGFloat(0), 74].map { (size, $0) } }) {
      let visible = CGRect(x: 0, y: dock, width: size.width, height: size.height - 37 - dock)
      let panel = PanelController.frame(in: visible, edge: edge)
      let small = Self.placed(.picture(real), .small, panel: panel, edge: edge, in: visible)
      let full = Self.placed(.picture(real), .full, panel: panel, edge: edge, in: visible)
      #expect(visible.contains(full.frame), "\(size): \(full.frame) left \(visible)")
      #expect(!full.frame.intersects(panel), "\(size): \(full.frame) covers \(panel)")
      #expect(full.frame.width >= small.frame.width)
      #expect(full.frame.height >= small.frame.height)
      #expect(small.switches == full.switches)
      #expect(PreviewPlacementTests.height(full.layout) <= full.frame.height)
      guard let shown = full.layout.picture else { continue }
      #expect(full.frame.width <= panel.minX - Self.gap * 2 || edge == .left)
      #expect(full.frame.width <= visible.maxX - panel.maxX - Self.gap * 2 || edge == .right)
      #expect(shown.width <= full.layout.mediaWidth)
      #expect(shown.height <= full.layout.mediaHeight)
      #expect(abs(shown.width / shown.height - real.width / real.height) < 0.001)
    }
  }

  @Test(arguments: [PreviewContent.picture(CGSize(width: 300, height: 200)), .unreadable])
  func aPictureThatAlreadyFitsLooksTheSameInBothSizes(_ content: PreviewContent) {
    let visible = Self.laptop.visible
    let panel = PanelController.frame(in: visible, edge: .right)
    let small = Self.placed(content, .small, panel: panel, in: visible)
    let full = Self.placed(content, .full, panel: panel, in: visible)
    #expect(small == full)
    #expect(!small.switches)
  }

  @Test func longTextGrowsTallerAndKeepsItsWidth() throws {
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    let visible = Self.laptop.visible
    let panel = PanelController.frame(in: visible, edge: .right)
    func placed(_ lines: Int, _ size: PreviewSize) throws -> PreviewPlacement {
      let text = (1...lines).map { "Line \($0)" }.joined(separator: "\n")
      let thought = try fixture.addText(text, daysAgo: 0.1)
      return PreviewWindowController.placement(
        beside: panel, edge: .right, in: visible, size: size, content: .text
      ) { PreviewWindowController.height(of: thought, layout: $0) }
    }
    let small = try placed(30, .small)
    let full = try placed(30, .full)
    #expect(small.switches)
    #expect(full.frame.width == small.frame.width)
    #expect(full.frame.height > small.frame.height)
    #expect(full.frame.height < visible.height - 2 * Self.gap)
    let endless = try placed(400, .full)
    #expect(endless.frame.height <= visible.height - 2 * Self.gap)
    #expect(visible.contains(endless.frame))
    #expect(try !placed(2, .full).switches)
  }

  @Test func theRealSizeFollowsTheResolutionThePictureWasSavedWith() async throws {
    let folder = TempFolder()
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    for (points, expected) in [(400.0, 400.0), (200, 200), (100, 200)] {
      let bitmap = try #require(NSBitmapImageRep(data: ListFixture.png(width: 400, height: 200)))
      bitmap.size = CGSize(width: points, height: points / 2)
      let url = folder.url.appendingPathComponent("\(Int(points)).png")
      try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
      #expect(
        await PreviewImageLoader.realSize(of: url)
          == CGSize(width: expected, height: expected / 2))
    }
    let missing = folder.url.appendingPathComponent("missing.png")
    #expect(await PreviewImageLoader.realSize(of: missing) == nil)
  }

  @MainActor
  final class Stage {
    let fixture: ListFixture
    let preferences: Preferences
    let preview: PreviewWindowController
    let anchor = PanelController.frame(in: PreviewSizeTests.laptop.visible, edge: .right)

    init(
      size: PreviewSize = .small,
      realSize: @escaping @Sendable (URL) async -> CGSize? = PreviewImageLoader.realSize
    ) throws {
      let fixture = try ListFixture()
      let preferences = Preferences(defaults: try Throwaway.defaults())
      preferences.previewSize = size
      let anchor = anchor
      let preview = PreviewWindowController(
        list: fixture.model, preferences: preferences, anchor: { (anchor, .right) },
        screens: { [PreviewSizeTests.laptop] }, realSize: realSize)
      fixture.model.onPreviewChange = { preview.update(showing: $0) }
      fixture.model.onCommand = { if $0 == .togglePreviewSize { preview.switchSize() } }
      self.fixture = fixture
      self.preferences = preferences
      self.preview = preview
    }

    func open(_ thought: Thought) throws {
      try fixture.reload()
      fixture.model.focus = .list
      fixture.model.select(thought.file.lastPathComponent, extend: false)
      fixture.model.perform(.preview)
    }

    func window() throws -> NSWindow {
      try #require(
        NSApp.windows.first {
          $0 is PreviewPanel && $0.isVisible && $0.frame == preview.frame
        })
    }

    func click() async throws {
      let window = try window()
      let point = CGPoint(x: window.frame.width / 2, y: window.frame.height - 150)
      for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: kind, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        window.sendEvent(event)
        try await Task.sleep(for: .milliseconds(30))
      }
    }

    func frame(_ size: PreviewSize, _ real: CGSize) throws -> CGRect {
      let thought = try #require(fixture.model.previewThought)
      return PreviewWindowController.placement(
        beside: anchor, edge: .right, in: PreviewSizeTests.laptop.visible, size: size,
        content: .picture(real)
      ) { PreviewWindowController.height(of: thought, layout: $0) }.frame
    }

    func shows(_ size: PreviewSize, _ real: CGSize) async throws -> Bool {
      let expected = try frame(size, real)
      return await PanelHarness.waitUntil {
        self.preview.isVisible && self.preview.frame == expected
      }
    }
  }

  @Test func theChosenSizeStaysForTheNextThoughtAndTheNextOpening() async throws {
    let stage = try Stage()
    let list = stage.fixture.model
    let older = try stage.fixture.addScreenshot(note: "", daysAgo: 0.4, pixels: (900, 700))
    let newer = try stage.fixture.addScreenshot(note: "", daysAgo: 0.3, pixels: (1100, 500))
    try stage.open(newer)
    let wide = CGSize(width: 1100, height: 500)
    #expect(stage.preview.frame == (try stage.frame(.small, wide)))
    list.perform(.togglePreviewSize)
    #expect(try await stage.shows(.full, wide))
    #expect(stage.preview.frame.width > PreviewCardLayout.fullWidth)
    list.perform(.move(-1))
    #expect(list.isPreviewing)
    #expect(list.previewThought?.id == older.id)
    #expect(stage.preview.isVisible)
    #expect(try await stage.shows(.full, CGSize(width: 900, height: 700)))
    list.perform(.preview)
    #expect(!stage.preview.isVisible)
    list.perform(.preview)
    #expect(try await stage.shows(.full, CGSize(width: 900, height: 700)))
    list.perform(.togglePreviewSize)
    #expect(stage.preview.frame == (try stage.frame(.small, CGSize(width: 900, height: 700))))
    #expect(stage.preferences.previewSize == .small)
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
  }

  @Test func switchingDoesNothingWithoutAPreviewOrWhenTheThoughtAlreadyFits() throws {
    let stage = try Stage()
    let text = try stage.fixture.addText("Short", daysAgo: 0.1)
    try stage.open(text)
    let frame = stage.preview.frame
    stage.fixture.model.perform(.togglePreviewSize)
    #expect(stage.preview.frame == frame)
    #expect(stage.preferences.previewSize == .small)
    stage.fixture.model.perform(.preview)
    stage.fixture.model.perform(.togglePreviewSize)
    #expect(!stage.preview.isVisible)
    #expect(stage.preferences.previewSize == .small)
  }

  @Test func aLateSizeForAThoughtTheUserLeftIsDropped() async throws {
    let slow = AsyncStream.makeStream(of: Void.self)
    let stage = try Stage(size: .full) { url in
      let real = await PreviewImageLoader.realSize(of: url)
      if real?.width == 1100 { for await _ in slow.stream {} }
      return real
    }
    try stage.fixture.addScreenshot(note: "", daysAgo: 0.4, pixels: (900, 700))
    let newer = try stage.fixture.addScreenshot(note: "", daysAgo: 0.3, pixels: (1100, 500))
    try stage.open(newer)
    stage.fixture.model.perform(.move(-1))
    let left = CGSize(width: 900, height: 700)
    #expect(try await stage.shows(.full, left))
    slow.continuation.finish()
    await ListFixture.settle()
    #expect(stage.preview.frame == (try stage.frame(.full, left)))
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
  }

  @Test func aSlowDriveOpensTheSmallSizeUntilTheRealSizeIsKnown() async throws {
    let slow = AsyncStream.makeStream(of: Void.self)
    let stage = try Stage(size: .full) { url in
      for await _ in slow.stream {}
      return await PreviewImageLoader.realSize(of: url)
    }
    let shot = try stage.fixture.addScreenshot(note: "", daysAgo: 0.3, pixels: (1100, 500))
    try stage.open(shot)
    let real = CGSize(width: 1100, height: 500)
    #expect(try await stage.shows(.small, real))
    #expect(stage.preview.isVisible)
    slow.continuation.finish()
    #expect(try await stage.shows(.full, real))
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
  }

  @Test func theSwitchIsAButtonNamedAfterTheOtherSize() throws {
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    let shot = try fixture.addScreenshot(note: "", daysAgo: 0.3)
    var presses = 0
    func card(_ size: PreviewSize?) -> NSView {
      VoiceOver.host(
        PreviewView(thought: shot, image: nil, switchableSize: size, onSwitch: { presses += 1 }),
        width: PreviewCardLayout.fullWidth)
    }
    VoiceOver.press("Full size", shownBy: card(.small))
    VoiceOver.press("Small size", shownBy: card(.full))
    #expect(presses == 2)
    #expect(!VoiceOver.names(shownBy: card(nil)).contains { $0.contains("size") })
  }

  @Test func aClickOnThePictureSwitchesTheSize() async throws {
    let stage = try Stage()
    let shot = try stage.fixture.addScreenshot(note: "", daysAgo: 0.3, pixels: (1100, 500))
    try stage.open(shot)
    let real = CGSize(width: 1100, height: 500)
    #expect(await PanelHarness.waitUntil { stage.preview.loadedImage == shot.imageFileURL })
    try await stage.click()
    #expect(try await stage.shows(.full, real))
    #expect(stage.preferences.previewSize == .full)
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
  }

  @Test func aClickOnLongTextSwitchesTheSize() async throws {
    let stage = try Stage()
    let text = (1...60).map { "Line \($0)" }.joined(separator: "\n")
    try stage.open(try stage.fixture.addText(text, daysAgo: 0.1))
    let small = stage.preview.frame
    try stage.window().displayIfNeeded()
    try await Task.sleep(for: .milliseconds(100))
    try await stage.click()
    #expect(await PanelHarness.waitUntil { stage.preview.frame.height > small.height })
    #expect(stage.preferences.previewSize == .full)
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
  }

  @Test func steppingInTheFullSizeKeepsTheWholeOldCardUntilTheNextOneIsMeasured() async throws {
    let slow = AsyncStream.makeStream(of: Void.self)
    let stage = try Stage(size: .full) { url in
      let real = await PreviewImageLoader.realSize(of: url)
      if real?.width == 900 { for await _ in slow.stream {} }
      return real
    }
    try stage.fixture.addScreenshot(note: "Older", daysAgo: 0.4, pixels: (900, 700))
    let newer = try stage.fixture.addScreenshot(note: "Newer", daysAgo: 0.3, pixels: (1100, 500))
    try stage.open(newer)
    let wide = CGSize(width: 1100, height: 500)
    #expect(try await stage.shows(.full, wide))
    let before = stage.preview.frame
    let card = try #require(try stage.window().contentView)
    stage.fixture.model.perform(.move(-1))
    try await Task.sleep(for: .milliseconds(50))
    #expect(stage.preview.frame == before)
    #expect(VoiceOver.names(shownBy: card).contains("Newer"))
    #expect(!VoiceOver.names(shownBy: card).contains("Older"))
    slow.continuation.finish()
    #expect(try await stage.shows(.full, CGSize(width: 900, height: 700)))
    #expect(VoiceOver.names(shownBy: card).contains("Older"))
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
  }

  @Test func closingThePreviewDropsItsCardAndPicture() async throws {
    let stage = try Stage(size: .full)
    let shot = try stage.fixture.addScreenshot(note: "Big", daysAgo: 0.3, pixels: (1100, 500))
    try stage.open(shot)
    #expect(await PanelHarness.waitUntil { stage.preview.loadedImage == shot.imageFileURL })
    let card = try #require(try stage.window().contentView)
    #expect(VoiceOver.names(shownBy: card).contains("Big"))
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
    #expect(VoiceOver.names(shownBy: card).isEmpty)
  }

  @Test func askingForTheFullSizeAgainWhileASlowDriveAnswersKeepsIt() async throws {
    let slow = AsyncStream.makeStream(of: Void.self)
    let stage = try Stage(size: .full) { url in
      for await _ in slow.stream {}
      return await PreviewImageLoader.realSize(of: url)
    }
    let shot = try stage.fixture.addScreenshot(note: "", daysAgo: 0.3, pixels: (1100, 500))
    try stage.open(shot)
    let real = CGSize(width: 1100, height: 500)
    #expect(await PanelHarness.waitUntil { stage.preview.isVisible })
    stage.fixture.model.perform(.togglePreviewSize)
    slow.continuation.finish()
    #expect(try await stage.shows(.full, real))
    #expect(stage.preferences.previewSize == .full)
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
  }

  @Test func switchingBeforeASmallPictureIsMeasuredKeepsTheChosenSize() async throws {
    let slow = AsyncStream.makeStream(of: Void.self)
    let stage = try Stage { url in
      for await _ in slow.stream {}
      return await PreviewImageLoader.realSize(of: url)
    }
    let shot = try stage.fixture.addScreenshot(note: "", daysAgo: 0.3, pixels: (300, 200))
    try stage.open(shot)
    stage.fixture.model.perform(.togglePreviewSize)
    slow.continuation.finish()
    await ListFixture.settle()
    #expect(stage.preferences.previewSize == .small)
    #expect(stage.preview.frame == (try stage.frame(.small, CGSize(width: 300, height: 200))))
    try await PreviewPlacementTests.close(stage.preview, stage.fixture)
  }

  @Test func theNarrowestCardDropsOpenOriginalToKeepItsOtherKeysWhole() throws {
    let fixture = try ListFixture()
    defer { withExtendedLifetime(fixture) {} }
    let shot = try fixture.addScreenshot(
      note: "", daysAgo: 0.3, source: Source(app: "Editor", bundleID: "com.example.editor"))
    func names(_ layout: PreviewCardLayout) -> [String] {
      VoiceOver.names(
        in: PreviewView(thought: shot, image: nil, layout: layout, switchableSize: .small),
        width: layout.width)
    }
    #expect(names(.full).contains("Open original"))
    #expect(!names(.narrowest).contains("Open original"))
    #expect(names(.narrowest).contains("Full size"))
  }
}

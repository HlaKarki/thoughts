import AppKit
import SwiftUI
import Testing

@testable import Thoughts

@MainActor
struct SettingsRowTests {
  private static let line = "Needed for image previews."

  private func height(
    note: RowNote? = nil, keepsTwoLines: Bool = false, base: CGFloat = RowHeight.window
  ) -> CGFloat {
    let row = SettingsRow(
      title: "Paste from other apps", note: note, keepsTwoLines: keepsTwoLines, base: base
    ) {
      Button("Open Privacy & Security") {}
    }
    return NSHostingView(rootView: row.frame(width: 476)).fittingSize.height
  }

  @Test func onlyALineUnderTheLabelMakesARowTaller() {
    #expect(height() == 44)
    #expect(height(base: RowHeight.sheet) == 38)
    #expect(height(note: .help(Self.line)) == 56)
    #expect(height(note: .help(Self.line), base: RowHeight.sheet) == 56)
  }

  @Test func theRowsBelowStayPutWhenAKeptLineAppearsOrAWarningReplacesIt() {
    #expect(height(keepsTwoLines: true) == 56)
    #expect(height(note: .help(Self.line), keepsTwoLines: true) == 56)
    #expect(height(note: .warning(Self.line), keepsTwoLines: true) == 56)
    #expect(height(note: .warning(Self.line)) == 56)
  }

  @Test func aLineTooLongForTheRowWrapsInsteadOfBeingCutOff() {
    let long = Array(repeating: Self.line, count: 6).joined(separator: " ")
    #expect(height(note: .help(long)) > 56)
    #expect(height(note: .warning(long)) > 56)
  }

  @Test func voiceOverReadsTheLineTogetherWithItsLabel() {
    let row = SettingsRow(title: "Paste from other apps", note: .warning(Self.line)) {
      Text("Blocked")
    }
    #expect(
      VoiceOver.names(in: row) == ["Paste from other apps, Needed for image previews.", "Blocked"])
  }

  private func luminance(_ color: NSColor) -> Double {
    zip([color.redComponent, color.greenComponent, color.blueComponent], [0.2126, 0.7152, 0.0722])
      .map { channel, weight in
        weight * (channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4))
      }
      .reduce(0, +)
  }

  private func contrast(of text: NSColor, on background: Color) throws -> Double {
    let text = try #require(text.usingColorSpace(.sRGB))
    let card = try #require(NSColor(background).usingColorSpace(.sRGB))
    let alpha = text.alphaComponent
    let drawn = NSColor(
      srgbRed: text.redComponent * alpha + card.redComponent * (1 - alpha),
      green: text.greenComponent * alpha + card.greenComponent * (1 - alpha),
      blue: text.blueComponent * alpha + card.blueComponent * (1 - alpha), alpha: 1)
    let pair = [luminance(drawn), luminance(card)].sorted()
    return (pair[1] + 0.05) / (pair[0] + 0.05)
  }

  @Test(arguments: [(NSAppearance.Name.aqua, ColorScheme.light), (.darkAqua, .dark)])
  func grayTextIsReadableOnTheCardAndOnThePage(_ name: NSAppearance.Name, _ scheme: ColorScheme)
    throws
  {
    let appearance = try #require(NSAppearance(named: name))
    var resolved: NSColor?
    appearance.performAsCurrentDrawingAppearance {
      resolved = NSColor(Color.helpGray).usingColorSpace(.sRGB)
    }
    let gray = try #require(resolved)
    #expect(try contrast(of: gray, on: Palette(scheme: scheme).group) >= 4.5)
    #expect(try contrast(of: gray, on: Palette(scheme: scheme).settingsWindow) >= 4.5)
  }

  @Test(arguments: [
    (NSAppearance.Name.accessibilityHighContrastAqua, ColorScheme.light),
    (.accessibilityHighContrastDarkAqua, .dark),
  ])
  func increaseContrastMakesGrayTextStronger(_ name: NSAppearance.Name, _ scheme: ColorScheme)
    throws
  {
    let gray = NSColor.helpGray(for: name)
    #expect(try contrast(of: gray, on: Palette(scheme: scheme).group) >= 7)
    #expect(try contrast(of: gray, on: Palette(scheme: scheme).settingsWindow) >= 7)
  }
}

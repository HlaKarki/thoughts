import Foundation
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct PreferencesTests {
  static func defaults() throws -> UserDefaults {
    let defaults = try Throwaway.defaults()
    return defaults
  }

  @Test func theMenuBarIconIsOnUntilTheUserTurnsItOff() throws {
    let defaults = try Self.defaults()
    let preferences = Preferences(defaults: defaults)
    #expect(preferences.showsMenuBarIcon)
    preferences.showsMenuBarIcon = false
    #expect(!Preferences(defaults: defaults).showsMenuBarIcon)
    preferences.showsMenuBarIcon = true
    #expect(Preferences(defaults: defaults).showsMenuBarIcon)
  }

  @Test func thePreviewSizeIsSmallUntilTheUserPicksFullAndThenStays() throws {
    let defaults = try Self.defaults()
    #expect(Preferences(defaults: defaults).previewSize == .small)
    Preferences(defaults: defaults).previewSize = .full
    #expect(Preferences(defaults: defaults).previewSize == .full)
    defaults.set("enormous", forKey: "previewSize")
    #expect(Preferences(defaults: defaults).previewSize == .small)
  }
}

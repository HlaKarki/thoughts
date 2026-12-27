import Foundation
import Testing

@testable import Thoughts

@MainActor
@Suite(.throwaway)
struct MenuBarCopyTests {
  @Test func everyPlaceThatNamesTheIconOnlyDoesSoWhileItIsShown() {
    for shown in [true, false] {
      let texts = [
        MenuBarCopy.summonKeyMessage(iconShown: shown),
        MenuBarCopy.settingsExplanation(iconShown: shown),
      ]
      for text in texts.compactMap(\.self) {
        #expect(text.localizedCaseInsensitiveContains("icon") == shown)
      }
    }
  }

  @Test func theIconCopyNamesTheMenuChoiceAndNeverClaimsAClickShowsThePanel() {
    let text = MenuBarCopy.summonKeyMessage(iconShown: true)
    #expect(text.contains("Show Thoughts"))
    #expect(text.contains("menu bar"))
    #expect(!text.localizedCaseInsensitiveContains("click"))
  }

  @Test func theFirstRunAlwaysSaysTheSummonKeyShowsAndHidesThePanel() {
    #expect(MenuBarCopy.summonKeyMessage(iconShown: false).contains("show or hide the panel"))
    #expect(MenuBarCopy.summonKeyMessage(iconShown: true).contains("show or hide the panel"))
  }

  @Test func settingsSaysHowToReachThePanelOnlyWhenTheIconIsHidden() throws {
    #expect(MenuBarCopy.settingsExplanation(iconShown: true) == nil)
    let hidden = try #require(MenuBarCopy.settingsExplanation(iconShown: false))
    #expect(hidden.contains("summon key"))
    #expect(hidden.contains("open Thoughts again"))
  }

  @Test func theFirstRunStepAndTheSettingsRowReadTheSameSetting() throws {
    let preferences = try SettingsFixtures.preferences()
    #expect(preferences.showsMenuBarIcon)
    let model = try SettingsFixtures.firstRun(system: FakeSystem(), preferences: preferences)
    #expect(model.preferences.showsMenuBarIcon)
    preferences.showsMenuBarIcon = false
    #expect(!model.preferences.showsMenuBarIcon)
  }
}

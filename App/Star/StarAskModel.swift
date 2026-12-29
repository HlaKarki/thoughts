import Foundation
import Observation

@MainActor
@Observable
final class StarAskModel {
  @ObservationIgnored private let preferences: Preferences
  private let list: ListModel
  private let input: InputModel
  @ObservationIgnored private let open: @MainActor (URL) -> Bool
  private var offered = false

  init(
    preferences: Preferences, list: ListModel, input: InputModel,
    open: @escaping @MainActor (URL) -> Bool
  ) {
    self.preferences = preferences
    self.list = list
    self.input = input
    self.open = open
  }

  var isShown: Bool { offered && !isInterrupted }

  var isInterrupted: Bool {
    list.focus == .search || !list.query.isEmpty || list.editing != nil
      || list.storageProblem != nil || input.attachment != nil || input.isDropTargeted
  }

  func panelWillShow() {
    let thoughts = list.entries.compactMap(\.thought)
    let ask = StarAsk(
      thoughts: thoughts.count, oldest: thoughts.map(\.created).min(),
      openings: preferences.starAskOpenings, answered: preferences.starAskAnswered)
    offered = !isBusy && ask.isDue(at: list.now)
    if offered { preferences.starAskOpenings += 1 }
  }

  func leave() {
    offered = false
  }

  func decline() {
    preferences.starAskAnswered = true
    offered = false
  }

  func star() {
    decline()
    _ = open(StarAsk.page)
  }

  private var isBusy: Bool {
    !preferences.firstRunDone || isInterrupted || !input.text.isEmpty || list.strip.isFiltering
      || list.isMenuOpen || list.isPickerOpen || list.isLabelMenuOpen || list.isNameOpen
      || list.isPreviewing
  }
}

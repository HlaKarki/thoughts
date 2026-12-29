import SwiftUI

enum Focus: Equatable, Hashable {
  case input
  case search
  case list
  case menu
  case edit
  case picker
  case name
  case labelMenu

  var stepsLabels: Bool {
    self != .edit && self != .menu && self != .picker && self != .name && self != .labelMenu
  }
}

enum PanelOverlay: Equatable {
  case none
  case menu
  case suggestions
  case picker
  case name
  case labelMenu
}

enum KeyCommand: Equatable {
  case add
  case selectNewest
  case focusSearch
  case clearSearch
  case hidePanel
  case removeAttachment
  case move(Int)
  case extend(Int)
  case selectAll
  case edit
  case saveEdit
  case cancelEdit
  case toggleDone
  case copy
  case cut
  case copyPath
  case preview
  case togglePreviewSize
  case openSource
  case showInFinder
  case delete
  case clearDone
  case actionsMenu
  case backToInput
  case type(String)
  case menuMove(Int)
  case menuRun
  case menuClose
  case stepLabel(Int)
  case pickHashtag
  case suggestMove(Int)
  case suggestPick
  case suggestClose
  case openLabels
  case pickerMove(Int)
  case pickerPick
  case pickerToggle
  case pickerClose
  case labelMenuMove(Int)
  case openLabelMenu
  case labelMenuPick
  case labelMenuToggle
  case labelMenuClose
  case newLabel
  case renameLabel(String)
  case deleteLabel(String)
  case nameSubmit
  case nameClose
  case clearHashtag
  case backToAll
  case ignore
}

struct KeyStroke: Equatable {
  let key: KeyEquivalent
  let modifiers: EventModifiers
  var characters = ""
}

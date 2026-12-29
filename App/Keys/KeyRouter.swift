import SwiftUI

enum KeyRouter {
  static func command(
    for press: KeyStroke, focus: Focus, overlay: PanelOverlay, inputIsEmpty: Bool,
    hasAttachment: Bool, labelIsSelected: Bool, hashtagIsActive: Bool
  ) -> KeyCommand? {
    let focus = Self.effectiveFocus(focus, overlay: overlay)
    let modifiers = press.modifiers
    if press.key == .escape, modifiers.isEmpty {
      if overlay == .picker { return .pickerClose }
      if overlay == .labelMenu { return .labelMenuClose }
      if overlay == .name { return .nameClose }
      if overlay == .suggestions { return .suggestClose }
      return escape(
        focus: focus, hasAttachment: hasAttachment, labelIsSelected: labelIsSelected,
        hashtagIsActive: hashtagIsActive)
    }
    if press.key == .tab, let delta = labelStep(modifiers), focus.stepsLabels {
      return .stepLabel(delta)
    }
    if press.key == KeyEquivalent("f"), modifiers == .command, focus != .menu, focus != .edit,
      focus != .picker, focus != .name, focus != .labelMenu
    {
      return .focusSearch
    }
    if press.key == KeyEquivalent("l"), modifiers == [.command, .shift] {
      return labelFilter(focus: focus, overlay: overlay)
    }
    switch focus {
    case .input:
      return input(press, inputIsEmpty: inputIsEmpty, suggesting: overlay == .suggestions)
    case .search: return search(press, hashtagIsActive: hashtagIsActive)
    case .list: return list(press)
    case .menu: return menu(press)
    case .edit: return editing(press)
    case .picker: return picker(press)
    case .name: return name(press)
    case .labelMenu: return labelMenu(press)
    }
  }

  private static func effectiveFocus(_ focus: Focus, overlay: PanelOverlay) -> Focus {
    switch overlay {
    case .menu: .menu
    case .picker: .picker
    case .name: .name
    case .labelMenu: .labelMenu
    default: focus
    }
  }

  private static func labelFilter(focus: Focus, overlay: PanelOverlay) -> KeyCommand? {
    switch focus {
    case .labelMenu: .labelMenuClose
    case .input where overlay == .suggestions: nil
    case .input, .search, .list: .openLabelMenu
    default: nil
    }
  }

  private static func labelStep(_ modifiers: EventModifiers) -> Int? {
    switch modifiers {
    case .control: 1
    case [.control, .shift]: -1
    default: nil
    }
  }

  private static func escape(
    focus: Focus, hasAttachment: Bool, labelIsSelected: Bool, hashtagIsActive: Bool
  ) -> KeyCommand {
    switch focus {
    case .input:
      if hasAttachment {
        .removeAttachment
      } else if hashtagIsActive {
        .clearHashtag
      } else if labelIsSelected {
        .backToAll
      } else {
        .hidePanel
      }
    case .search: hashtagIsActive ? .clearHashtag : .clearSearch
    case .list: .backToInput
    case .menu: .menuClose
    case .edit: .cancelEdit
    case .picker: .pickerClose
    case .name: .nameClose
    case .labelMenu: .labelMenuClose
    }
  }

  private static func input(_ press: KeyStroke, inputIsEmpty: Bool, suggesting: Bool)
    -> KeyCommand?
  {
    switch (press.key, press.modifiers) {
    case (.tab, []) where suggesting: .suggestPick
    case (.upArrow, []) where suggesting: .suggestMove(-1)
    case (.downArrow, []) where suggesting: .suggestMove(1)
    case (KeyEquivalent("l"), .command): .openLabels
    case (.return, []): .add
    case (.upArrow, []) where inputIsEmpty: .selectNewest
    default: nil
    }
  }

  private static func search(_ press: KeyStroke, hashtagIsActive: Bool) -> KeyCommand? {
    switch (press.key, press.modifiers) {
    case (.tab, []) where hashtagIsActive: .pickHashtag
    case (.downArrow, []), (.return, []), (.return, .shift): .move(1)
    default: nil
    }
  }

  private static func editing(_ press: KeyStroke) -> KeyCommand? {
    switch (press.key, press.modifiers) {
    case (.return, []): .saveEdit
    case (KeyEquivalent("l"), .command): .openLabels
    default: nil
    }
  }

  private static func picker(_ press: KeyStroke) -> KeyCommand? {
    switch (press.key, press.modifiers) {
    case (.upArrow, []): .pickerMove(-1)
    case (.downArrow, []): .pickerMove(1)
    case (.return, []): .pickerPick
    case (.return, .command): .pickerToggle
    case (KeyEquivalent("l"), .command): .pickerClose
    case (.tab, []), (.tab, .shift): .ignore
    default: nil
    }
  }

  private static func labelMenu(_ press: KeyStroke) -> KeyCommand? {
    switch (press.key, press.modifiers) {
    case (.upArrow, []): .labelMenuMove(-1)
    case (.downArrow, []): .labelMenuMove(1)
    case (.return, []): .labelMenuPick
    case (.return, .command): .labelMenuToggle
    case (.tab, []), (.tab, .shift): .ignore
    default: nil
    }
  }

  private static func name(_ press: KeyStroke) -> KeyCommand? {
    switch (press.key, press.modifiers) {
    case (.return, []): .nameSubmit
    case (.tab, []), (.tab, .shift): .ignore
    default: nil
    }
  }

  private static func menu(_ press: KeyStroke) -> KeyCommand? {
    switch (press.key, press.modifiers) {
    case (.upArrow, []): .menuMove(-1)
    case (.downArrow, []): .menuMove(1)
    case (.return, []): .menuRun
    case (KeyEquivalent("k"), .command): .menuClose
    case (.tab, []), (.tab, .shift): .ignore
    default: nil
    }
  }

  private static func list(_ press: KeyStroke) -> KeyCommand? {
    switch (press.key, press.modifiers) {
    case (.upArrow, []): .move(-1)
    case (.downArrow, []): .move(1)
    case (.upArrow, .shift): .extend(-1)
    case (.downArrow, .shift): .extend(1)
    case (.return, []): .edit
    case (.return, .command): .toggleDone
    case (.space, []): .preview
    case (.space, .shift): .togglePreviewSize
    case (.delete, .command): .delete
    case (KeyEquivalent("c"), .command): .copy
    case (KeyEquivalent("x"), .command): .cut
    case (KeyEquivalent("a"), .command): .selectAll
    case (KeyEquivalent("c"), [.command, .shift]): .copyPath
    case (KeyEquivalent("o"), .command): .openSource
    case (KeyEquivalent("r"), .command): .showInFinder
    case (KeyEquivalent("k"), .command): .actionsMenu
    case (KeyEquivalent("l"), .command): .openLabels
    default: typed(press).map(KeyCommand.type)
    }
  }

  private static func typed(_ press: KeyStroke) -> String? {
    guard press.modifiers.isDisjoint(with: [.command, .control]) else { return nil }
    let scalars = press.characters.unicodeScalars
    guard !scalars.isEmpty, scalars.allSatisfy(isPrintable) else { return nil }
    return press.characters
  }

  private static func isPrintable(_ scalar: Unicode.Scalar) -> Bool {
    let functionKeys: ClosedRange<UInt32> = 0xF700...0xF8FF
    return !CharacterSet.controlCharacters.contains(scalar)
      && !CharacterSet.whitespacesAndNewlines.contains(scalar)
      && !functionKeys.contains(scalar.value)
  }
}

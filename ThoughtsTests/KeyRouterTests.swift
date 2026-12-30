import AppKit
import SwiftUI
import Testing

@testable import Thoughts

struct KeyRouterCase: Sendable, CustomTestStringConvertible {
  let name: String
  let key: KeyEquivalent
  var modifiers: EventModifiers = []
  var focus: Focus = .input
  var overlay: PanelOverlay = .none
  var labelIsSelected = false
  var hashtagIsActive = false
  var inputIsEmpty = true
  var hasAttachment = false
  var characters = ""
  let expected: KeyCommand?

  var testDescription: String { name }
}

enum KeyRouterCases {
  static let all: [KeyRouterCase] = input + search + list + menu + edit + openMenu + labels

  static let input: [KeyRouterCase] = [
    KeyRouterCase(name: "Return in the input adds", key: .return, expected: .add),
    KeyRouterCase(
      name: "Shift Return in the input is left to the field", key: .return, modifiers: .shift,
      expected: nil),
    KeyRouterCase(
      name: "Up in an empty input selects the newest", key: .upArrow, expected: .selectNewest),
    KeyRouterCase(
      name: "Up in a typed input stays in the field", key: .upArrow, inputIsEmpty: false,
      expected: nil),
    KeyRouterCase(
      name: "Command F in the input jumps to search", key: KeyEquivalent("f"),
      modifiers: .command, expected: .focusSearch),
    KeyRouterCase(name: "Esc in the input hides the panel", key: .escape, expected: .hidePanel),
    KeyRouterCase(
      name: "Esc with an attachment removes it", key: .escape, hasAttachment: true,
      expected: .removeAttachment),
    KeyRouterCase(
      name: "Command V is left to the field", key: KeyEquivalent("v"), modifiers: .command,
      expected: nil),
    KeyRouterCase(
      name: "Command C is left to the field", key: KeyEquivalent("c"), modifiers: .command,
      expected: nil),
    KeyRouterCase(
      name: "Command K needs a selection", key: KeyEquivalent("k"), modifiers: .command,
      expected: nil),
    KeyRouterCase(
      name: "Typing a letter is left to the field", key: KeyEquivalent("a"), characters: "a",
      expected: nil),
  ]

  static let search: [KeyRouterCase] = [
    KeyRouterCase(
      name: "Esc in search clears it", key: .escape, focus: .search, expected: .clearSearch),
    KeyRouterCase(
      name: "Down in search moves into the results", key: .downArrow, focus: .search,
      expected: .move(1)),
    KeyRouterCase(
      name: "Return in search moves into the results", key: .return, focus: .search,
      expected: .move(1)),
    KeyRouterCase(
      name: "Shift Return in search moves into the results", key: .return, modifiers: .shift,
      focus: .search, expected: .move(1)),
    KeyRouterCase(
      name: "Up in search is left to the field", key: .upArrow, focus: .search, expected: nil),
    KeyRouterCase(
      name: "Command F in search stays in search", key: KeyEquivalent("f"), modifiers: .command,
      focus: .search, expected: .focusSearch),
  ]

  static let list: [KeyRouterCase] = [
    KeyRouterCase(name: "Up moves up", key: .upArrow, focus: .list, expected: .move(-1)),
    KeyRouterCase(name: "Down moves down", key: .downArrow, focus: .list, expected: .move(1)),
    KeyRouterCase(
      name: "Shift Up extends up", key: .upArrow, modifiers: .shift, focus: .list,
      expected: .extend(-1)),
    KeyRouterCase(
      name: "Shift Down extends down", key: .downArrow, modifiers: .shift, focus: .list,
      expected: .extend(1)),
    KeyRouterCase(name: "Return edits", key: .return, focus: .list, expected: .edit),
    KeyRouterCase(
      name: "Command Return toggles done", key: .return, modifiers: .command, focus: .list,
      expected: .toggleDone),
    KeyRouterCase(
      name: "Command C copies", key: KeyEquivalent("c"), modifiers: .command, focus: .list,
      expected: .copy),
    KeyRouterCase(
      name: "Shift Command C copies the path", key: KeyEquivalent("c"),
      modifiers: [.command, .shift], focus: .list, expected: .copyPath),
    KeyRouterCase(name: "Space previews", key: .space, focus: .list, expected: .preview),
    KeyRouterCase(
      name: "Command O opens the source", key: KeyEquivalent("o"), modifiers: .command,
      focus: .list, expected: .openSource),
    KeyRouterCase(
      name: "Command R shows in Finder", key: KeyEquivalent("r"), modifiers: .command,
      focus: .list, expected: .showInFinder),
    KeyRouterCase(
      name: "Command Delete deletes", key: .delete, modifiers: .command, focus: .list,
      expected: .delete),
    KeyRouterCase(
      name: "Command X cuts", key: KeyEquivalent("x"), modifiers: .command, focus: .list,
      expected: .cut),
    KeyRouterCase(
      name: "Command A selects every thought", key: KeyEquivalent("a"), modifiers: .command,
      focus: .list, expected: .selectAll),
    KeyRouterCase(
      name: "Command K opens the actions menu", key: KeyEquivalent("k"), modifiers: .command,
      focus: .list, expected: .actionsMenu),
    KeyRouterCase(
      name: "Esc in the list goes back to the input", key: .escape, focus: .list,
      expected: .backToInput),
    KeyRouterCase(
      name: "Command F in the list jumps to search", key: KeyEquivalent("f"),
      modifiers: .command, focus: .list, expected: .focusSearch),
    KeyRouterCase(
      name: "Delete alone does nothing", key: .delete, focus: .list, characters: "\u{7F}",
      expected: nil),
    KeyRouterCase(
      name: "A letter types into the input", key: KeyEquivalent("a"), focus: .list,
      characters: "a", expected: .type),
    KeyRouterCase(
      name: "Shift keeps the case of a typed letter", key: KeyEquivalent("a"),
      modifiers: .shift, focus: .list, characters: "A", expected: .type),
    KeyRouterCase(
      name: "Option types the glyph it makes", key: KeyEquivalent("a"), modifiers: .option,
      focus: .list, characters: "å", expected: .type),
    KeyRouterCase(
      name: "An accent that reads as a space and a mark types", key: KeyEquivalent("s"),
      modifiers: [.option, .shift], focus: .list, characters: "\u{A0}\u{311}", expected: .type),
    KeyRouterCase(
      name: "Option Space does not type", key: .space, modifiers: .option, focus: .list,
      characters: "\u{A0}", expected: nil),
    KeyRouterCase(
      name: "A digit types", key: KeyEquivalent("1"), focus: .list, characters: "1",
      expected: .type),
    KeyRouterCase(
      name: "Shift and a symbol types the symbol", key: KeyEquivalent("1"), modifiers: .shift,
      focus: .list, characters: "!", expected: .type),
    KeyRouterCase(
      name: "Command with a free letter does not type", key: KeyEquivalent("j"),
      modifiers: .command, focus: .list, characters: "j", expected: nil),
    KeyRouterCase(
      name: "Control with a letter does not type", key: KeyEquivalent("a"), modifiers: .control,
      focus: .list, characters: "\u{1}", expected: nil),
    KeyRouterCase(
      name: "Tab does not type", key: .tab, focus: .list, characters: "\t", expected: nil),
    KeyRouterCase(
      name: "Forward delete does not type", key: KeyEquivalent("\u{F728}"), focus: .list,
      characters: "\u{F728}", expected: nil),
    KeyRouterCase(
      name: "A function key does not type", key: KeyEquivalent("\u{F708}"), focus: .list,
      characters: "\u{F708}", expected: nil),
    KeyRouterCase(
      name: "Shift Space switches the preview size", key: .space, modifiers: .shift,
      focus: .list, characters: " ", expected: .togglePreviewSize),
    KeyRouterCase(
      name: "Shift Return does not type", key: .return, modifiers: .shift, focus: .list,
      characters: "\r", expected: nil),
  ]

  static let edit: [KeyRouterCase] = [
    KeyRouterCase(name: "Return in an edit saves", key: .return, focus: .edit, expected: .saveEdit),
    KeyRouterCase(
      name: "Shift Return in an edit adds a line", key: .return, modifiers: .shift, focus: .edit,
      expected: nil),
    KeyRouterCase(
      name: "Esc in an edit cancels", key: .escape, focus: .edit, expected: .cancelEdit),
    KeyRouterCase(
      name: "Command F in an edit is left to the field", key: KeyEquivalent("f"),
      modifiers: .command, focus: .edit, expected: nil),
    KeyRouterCase(
      name: "Up in an edit is left to the field", key: .upArrow, focus: .edit, expected: nil),
    KeyRouterCase(
      name: "Down in an edit is left to the field", key: .downArrow, focus: .edit, expected: nil),
    KeyRouterCase(
      name: "Command V in an edit is left to the field", key: KeyEquivalent("v"),
      modifiers: .command, focus: .edit, expected: nil),
    KeyRouterCase(
      name: "Command C in an edit is left to the field", key: KeyEquivalent("c"),
      modifiers: .command, focus: .edit, expected: nil),
    KeyRouterCase(
      name: "Space in an edit is left to the field", key: .space, focus: .edit, expected: nil),
  ]

  static let menu: [KeyRouterCase] = [
    KeyRouterCase(
      name: "Down in the menu moves the highlight", key: .downArrow, focus: .menu,
      expected: .menuMove(1)),
    KeyRouterCase(
      name: "Up in the menu moves the highlight", key: .upArrow, focus: .menu,
      expected: .menuMove(-1)),
    KeyRouterCase(
      name: "Return in the menu runs the item", key: .return, focus: .menu, expected: .menuRun),
    KeyRouterCase(
      name: "Esc in the menu closes it", key: .escape, focus: .menu, expected: .menuClose),
    KeyRouterCase(
      name: "Command K in the menu closes it", key: KeyEquivalent("k"), modifiers: .command,
      focus: .menu, expected: .menuClose),
    KeyRouterCase(
      name: "Command F in the menu is left to the field", key: KeyEquivalent("f"),
      modifiers: .command, focus: .menu, expected: nil),
    KeyRouterCase(
      name: "Typing in the menu is left to the field", key: KeyEquivalent("m"), focus: .menu,
      characters: "m", expected: nil),
    KeyRouterCase(
      name: "Space in the menu is left to the field", key: .space, focus: .menu, expected: nil),
    KeyRouterCase(name: "Tab in the menu does nothing", key: .tab, focus: .menu, expected: .ignore),
    KeyRouterCase(
      name: "Shift Tab in the menu does nothing", key: .tab, modifiers: .shift, focus: .menu,
      expected: .ignore),
  ]

  static let labels: [KeyRouterCase] =
    [
      KeyRouterCase(
        name: "Esc in the input with a label selected goes back to All", key: .escape,
        labelIsSelected: true, expected: .backToAll),
      KeyRouterCase(
        name: "Esc in the input with an attachment and a label removes the attachment",
        key: .escape, labelIsSelected: true, hasAttachment: true, expected: .removeAttachment),
      KeyRouterCase(
        name: "Esc in search with a hashtag clears the hashtag", key: .escape, focus: .search,
        hashtagIsActive: true, expected: .clearHashtag),
      KeyRouterCase(
        name: "Tab in search with a hashtag picks it", key: .tab, focus: .search,
        hashtagIsActive: true, expected: .pickHashtag),
      KeyRouterCase(
        name: "Tab in search without a hashtag is left to the field", key: .tab, focus: .search,
        expected: nil),
      KeyRouterCase(
        name: "Control Tab in the menu does nothing", key: .tab, modifiers: .control, focus: .menu,
        expected: nil),
      KeyRouterCase(
        name: "Esc with suggestions open and the input focused closes them", key: .escape,
        overlay: .suggestions, expected: .suggestClose),
    ] + suggestions

  static let suggestions: [KeyRouterCase] =
    [
      KeyRouterCase(
        name: "Tab with suggestions picks", key: .tab, overlay: .suggestions, expected: .suggestPick
      ),
      KeyRouterCase(
        name: "Up with suggestions moves", key: .upArrow, overlay: .suggestions,
        inputIsEmpty: false,
        expected: .suggestMove(-1)),
      KeyRouterCase(
        name: "Down with suggestions moves", key: .downArrow, overlay: .suggestions,
        inputIsEmpty: false, expected: .suggestMove(1)),
      KeyRouterCase(
        name: "Return with suggestions saves", key: .return, overlay: .suggestions,
        inputIsEmpty: false, expected: .add),
      KeyRouterCase(
        name: "Esc beats the attachment and the label with suggestions", key: .escape,
        overlay: .suggestions, labelIsSelected: true, hasAttachment: true, expected: .suggestClose),
      KeyRouterCase(
        name: "Command L in the input opens the labels", key: KeyEquivalent("l"),
        modifiers: .command,
        expected: .openLabels),
      KeyRouterCase(
        name: "Tab in the input without suggestions is left to the field", key: .tab, expected: nil),
    ] + pickerKeys

  static let pickerKeys: [KeyRouterCase] =
    [Focus.input, .list, .edit, .search].flatMap { focus in
      [
        KeyRouterCase(
          name: "Esc with the picker open and \(focus) focused closes it", key: .escape,
          focus: focus, overlay: .picker, labelIsSelected: true, hashtagIsActive: true,
          hasAttachment: true, expected: .pickerClose),
        KeyRouterCase(
          name: "Up with the picker open and \(focus) focused moves", key: .upArrow,
          focus: focus, overlay: .picker, expected: .pickerMove(-1)),
        KeyRouterCase(
          name: "Down with the picker open and \(focus) focused moves", key: .downArrow,
          focus: focus, overlay: .picker, expected: .pickerMove(1)),
        KeyRouterCase(
          name: "Return with the picker open and \(focus) focused picks and closes", key: .return,
          focus: focus, overlay: .picker, expected: .pickerPick),
        KeyRouterCase(
          name: "Command Return with the picker open and \(focus) focused picks and stays",
          key: .return, modifiers: .command, focus: focus, overlay: .picker,
          expected: .pickerToggle),
        KeyRouterCase(
          name: "Command F with the picker open and \(focus) focused is left to the field",
          key: KeyEquivalent("f"), modifiers: .command, focus: focus, overlay: .picker,
          expected: nil),
        KeyRouterCase(
          name: "Control Tab with the picker open and \(focus) focused does nothing",
          key: .tab, modifiers: .control, focus: focus, overlay: .picker, expected: nil),
        KeyRouterCase(
          name: "Command L with the picker open and \(focus) focused closes it",
          key: KeyEquivalent("l"), modifiers: .command, focus: focus, overlay: .picker,
          expected: .pickerClose),
        KeyRouterCase(
          name: "Tab with the picker open and \(focus) focused does nothing", key: .tab,
          focus: focus, overlay: .picker, expected: .ignore),
      ]
    } + [
      KeyRouterCase(
        name: "Command L in the list opens the labels", key: KeyEquivalent("l"),
        modifiers: .command, focus: .list, expected: .openLabels),
      KeyRouterCase(
        name: "Command L in an edit opens the labels", key: KeyEquivalent("l"),
        modifiers: .command, focus: .edit, expected: .openLabels),
      KeyRouterCase(
        name: "Command L in search does nothing", key: KeyEquivalent("l"), modifiers: .command,
        focus: .search, expected: nil),
      KeyRouterCase(
        name: "Command Return in the label menu picks more", key: .return, modifiers: .command,
        focus: .labelMenu, overlay: .labelMenu, expected: .labelMenuToggle),
    ] + filterKey

  static let filterKey: [KeyRouterCase] =
    [Focus.input, .search, .list].map { focus in
      shiftCommandL("in \(focus) opens the label filter", focus, expected: .openLabelMenu)
    } + [
      shiftCommandL(
        "in the label filter closes it", .labelMenu, .labelMenu, expected: .labelMenuClose),
      shiftCommandL("over the hashtag popup does nothing", .input, .suggestions),
      shiftCommandL("in an edit does nothing", .edit),
      shiftCommandL("with the actions menu open does nothing", .menu, .menu),
      shiftCommandL("with the label picker open does nothing", .picker, .picker),
      shiftCommandL("with the name field open does nothing", .name, .name),
    ]

  private static func shiftCommandL(
    _ name: String, _ focus: Focus, _ overlay: PanelOverlay = .none,
    expected: KeyCommand? = nil
  ) -> KeyRouterCase {
    KeyRouterCase(
      name: "Shift Command L \(name)", key: KeyEquivalent("l"), modifiers: [.command, .shift],
      focus: focus, overlay: overlay, expected: expected)
  }

  static let openMenu: [KeyRouterCase] = [Focus.search, .list, .input, .edit].flatMap { focus in
    [
      KeyRouterCase(
        name: "Up with the menu open and \(focus) focused moves the highlight", key: .upArrow,
        focus: focus, overlay: .menu, expected: .menuMove(-1)),
      KeyRouterCase(
        name: "Down with the menu open and \(focus) focused moves the highlight",
        key: .downArrow, focus: focus, overlay: .menu, expected: .menuMove(1)),
      KeyRouterCase(
        name: "Return with the menu open and \(focus) focused runs the item", key: .return,
        focus: focus, overlay: .menu, expected: .menuRun),
      KeyRouterCase(
        name: "Esc with the menu open and \(focus) focused closes it", key: .escape,
        focus: focus, overlay: .menu, expected: .menuClose),
      KeyRouterCase(
        name: "Command K with the menu open and \(focus) focused closes it",
        key: KeyEquivalent("k"), modifiers: .command, focus: focus, overlay: .menu,
        expected: .menuClose),
      KeyRouterCase(
        name: "Command F with the menu open and \(focus) focused is left to the field",
        key: KeyEquivalent("f"), modifiers: .command, focus: focus, overlay: .menu,
        expected: nil),
      KeyRouterCase(
        name: "Tab with the menu open and \(focus) focused does nothing", key: .tab,
        focus: focus, overlay: .menu, expected: .ignore),
      KeyRouterCase(
        name: "Shift Tab with the menu open and \(focus) focused does nothing", key: .tab,
        modifiers: .shift, focus: focus, overlay: .menu, expected: .ignore),
    ]
  }
}

struct KeyRouterTests {
  @Test func escapeOrder() {
    func escape(
      _ focus: Focus, overlay: PanelOverlay = .none, label: Bool = false,
      attachment: Bool = false, hashtag: Bool = false
    ) -> KeyCommand? {
      KeyRouter.command(
        for: KeyStroke(key: .escape, modifiers: []), focus: focus, overlay: overlay,
        inputIsEmpty: true, hasAttachment: attachment, labelIsSelected: label,
        hashtagIsActive: hashtag)
    }
    #expect(escape(.input, overlay: .picker, label: true, attachment: true) == .pickerClose)
    #expect(escape(.input, overlay: .suggestions, label: true, attachment: true) == .suggestClose)
    #expect(escape(.input, label: true, attachment: true, hashtag: true) == .removeAttachment)
    #expect(escape(.input, label: true, hashtag: true) == .clearHashtag)
    #expect(escape(.input, label: true) == .backToAll)
    #expect(escape(.input) == .hidePanel)
    #expect(escape(.search, hashtag: true) == .clearHashtag)
  }

  @Test(arguments: KeyRouterCases.all)
  func mapsKey(_ c: KeyRouterCase) {
    let command = KeyRouter.command(
      for: KeyStroke(key: c.key, modifiers: c.modifiers, characters: c.characters), focus: c.focus,
      overlay: c.overlay, inputIsEmpty: c.inputIsEmpty, hasAttachment: c.hasAttachment,
      labelIsSelected: c.labelIsSelected, hashtagIsActive: c.hashtagIsActive)
    #expect(command == c.expected)
  }

  @Test func keyEventsBecomeKeyStrokes() throws {
    func event(_ code: UInt16, _ typed: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
      try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
          context: nil, characters: typed, charactersIgnoringModifiers: typed.lowercased(),
          isARepeat: false, keyCode: code))
    }
    let copyPath = try #require(KeyStroke(event: event(8, "C", [.command, .shift])))
    #expect(
      copyPath
        == KeyStroke(key: KeyEquivalent("c"), modifiers: [.command, .shift], characters: "C"))
    let up = try #require(KeyStroke(event: event(126, "\u{F700}", [.numericPad, .function])))
    #expect(up == KeyStroke(key: .upArrow, modifiers: [], characters: "\u{F700}"))
    let enter = try #require(KeyStroke(event: event(76, "\u{3}", [.numericPad])))
    #expect(enter == KeyStroke(key: .return, modifiers: [], characters: "\u{3}"))
    let clear = try #require(KeyStroke(event: event(71, "\u{F739}", [.numericPad])))
    #expect(clear.key != .escape)
    let accent = try #require(KeyStroke(event: event(14, "", [.option])))
    #expect(accent.characters == "\u{B4}")
    let backTab = try #require(KeyStroke(event: event(48, "\u{19}", [.shift])))
    #expect(backTab == KeyStroke(key: .tab, modifiers: .shift, characters: "\u{19}"))
  }
}

# Changelog

This file lists what changes in each version of Thoughts. A minor version, like 1.1, adds features. A patch version, like 1.0.1, only fixes bugs.

## 1.7.0 (2026-12-31)

### Added

- Press ⇧⌘L to filter by a label from the keyboard. Type part of its name and press Return, or press ⌘Return to pick several. It is also in the ⌘K menu.
- The ⋯ menu has a link to star Thoughts on GitHub.

### Changed

- Picking a label closes the label picker. To pick several, press ⌘Return or ⌘-click, which keeps it open.
- While you filter by a label, a thought that loses that label leaves the list, and ⌘Z brings it back. It used to stay until you changed the filter.
- Clicking a thought no longer scrolls the list.

### Fixed

- The ⌘ shortcuts in the panel work while a keyboard without Latin letters is on, such as Korean or Russian.
- When you start typing with a thought selected, the first letter goes through your keyboard's input method, so Korean syllables and accents like é come out whole. Fast typing no longer loses the second letter.
- The thought you reach with the arrow keys is no longer hidden under the fade at the bottom of the list. The same goes for the lists of labels.
- A long thought you are editing scrolls inside its box, and the whole box stays on screen.
- Changing the filter or the search no longer leaves a hidden thought selected, and a thought that stays selected stays in view.
- ⌘Z and ⇧⌘Z say so when the filter hides the thought they changed.
- The command that Settings copies for Claude Code adds Thoughts for every folder. It used to add it only for the folder you ran the command in.

## 1.6.0 (2026-12-29)

### Added

- The preview you open with Space has two sizes. Press ⇧Space or click the picture or text to switch between the small size and the full size, which shows a screenshot at its real size or as large as fits beside the panel. Long text gets a taller preview. Thoughts remembers the size you picked.

## 1.5.0 (2026-12-26)

### Added

- In the list, ⌘X cuts the selected thoughts: it copies them like ⌘C and moves them to the Trash, and ⌘Z puts them back. Cut is also in the ⌘K menu.
- In the list, ⌘A selects every thought shown.
- In Settings, under Agents, Choose… lists the apps that can use your thoughts. Claude Desktop, LM Studio, Zed, OpenCode and Claude Duet are new in the list, and apps you don't have are at the bottom.

### Changed

- Settings is shorter and sorted into Shortcuts, Capture, Storage, General and Agents. Each watched folder has its own button to stop watching it, and the Storage folder menu has Change… and Show in Finder.
- When Settings can't move your thoughts, change Open at login or install the `thoughts` command, an alert says what failed and why.
- The Settings window is as tall as its content, so nothing is cut off. On a small display it stays inside the display and scrolls, also when you move through it with Tab. It no longer minimizes.

### Fixed

- A thought you add while the panel is open now shows in full at the bottom of the list, including its labels and its screenshot.
- New thoughts and screenshots now save when your folder is on a network drive, or on an ExFAT or FAT32 drive like most USB sticks. Before, saving there failed with "Operation not supported".
- When you change a thought and a network drive refuses to replace its file, or its connection drops at that moment, Thoughts now tries again and saves the change another way if it has to. Before, the thought could disappear.
- You can now undo a change to a thought on a network drive. Before, Thoughts said "Couldn't undo. The thought changed since then."
- ⌘Z now undoes several edits one by one. Before, undo stopped after the first one and did nothing until you restarted Thoughts. After an edit you cancel, ⌘Z now also undoes what you did before it.
- When a thought can't be deleted, it now stays selected instead of the one next to it. If your folder is on a drive with no Trash, like most network drives, the panel says so, and you can delete the thought in Finder.
- When you delete a thought and Thoughts can't read its file, for example because a network drive doesn't answer, the thought now stays in the list and the panel tells you. Before, it disappeared from the list while its file stayed.
- The message at the bottom of the panel no longer cuts off how to undo what you just did, for example after you delete several thoughts or rename a label.
- Gray text in Settings is easier to read in light and dark mode, and gets stronger when Increase Contrast is on.
- When a folder change fails after your thoughts are already in the new folder, labels and screenshot offers now follow that folder too.
- VoiceOver now says what each shortcut field is for, in Settings and when you set up Thoughts, and what the Install… button in Settings installs.
- Tab and Shift-Tab now move out of a shortcut field, in Settings and when you set up Thoughts.
- Settings now keeps your place for the keyboard when you come back to it from a dialog, another window or another app.
- After macOS asks for your password to install the `thoughts` command, Settings comes back to the front.
- While Settings is open, it now keeps up with what you change elsewhere: Paste from other apps, Open at login and the folder macOS saves screenshots to.

## 1.4.0 (2026-12-13)

### Added

- Labels: make your own, give them to thoughts as you save or later, and pick one in the strip to see only those thoughts.
- When the label strip has more labels than fit, a +N button stays at its right edge and opens a menu of every label with its thought count. The mouse wheel scrolls the strip sideways.

### Changed

- After this update, search reads the text in your screenshots again once, so screenshot text may take a moment to show up in results.

## 1.3.0 (2026-12-07)

### Added

- ⌘-click a thought to add it to the selection or take it out, so you can pick thoughts that aren't next to each other.

### Fixed

- Update available and Check for updates… bring the update window in front of other apps. Before, it could open behind them, so the click seemed to do nothing.

## 1.2.0 (2026-12-04)

### Added

- Settings has an Agents section that connects Claude Code, Codex, Cursor or VS Code to Thoughts in one step, and can put the `thoughts` command in Terminal.
- Open Thoughts Folder in the ⋯ menu and the menu bar menu shows your thoughts folder in Finder.
- Search understands quoted phrases and the filters `is:done`, `is:open`, `is:cleared`, `is:image` and `app:Name`, in the panel, the command line and MCP.
- Agents can edit a thought, move one to the Trash and clear done thoughts. The command line has `edit`, `delete` and `clear-done`.
- Agents can see a screenshot and read its text, and can add an image without a file on disk.
- MCP clients can list your open thoughts as resources, and hear when they change.
- `thoughts mcp --http` serves MCP clients on this Mac that connect by address. It is off unless you start it, and every request needs the token that `thoughts mcp --show-token` prints.
- `thoughts add` takes `--url` and `--title`. `thoughts list` and `thoughts search` take `--limit`, `--since` and `--before`.

### Changed

- The MCP list and search tools return a page at a time, newest first, with a total. They returned every thought at once before.
- Search through MCP answers within about 5 seconds and says how many screenshots it is still reading.
- MCP tools say which argument is wrong and refuse ones they don't know.
- Finding a thought by its ID no longer reads every file.

## 1.1.1 (2026-12-04)

### Fixed

- The panel checks for changes each time it opens, so it no longer misses a thought the command line or an agent already indexed.
- After you delete a thought, the highlight stays where it was instead of jumping down a row.

## 1.1.0 (2026-11-27)

### Changed

- First run has a new look. Each step shows what it sets up, like the keys to press or the switch to find in System Settings, and tells you when Thoughts is waiting for that switch.

### Fixed

- First run now moves on as soon as you turn on Thoughts under Accessibility. Before, Continue could stay off until you turned it off and on again.
- The Back and Continue buttons in first run are no longer cut off at the bottom of the window.

## 1.0.0 (2026-11-27)

The first release. Thoughts needs macOS 15.4 or later.

### Added

- A panel at the edge of the screen. Press ⌥N in any app, or choose Show Thoughts from the menu bar icon, to show it. You can drag it anywhere, and it snaps to an edge when you drop it near one.
- Press Shift twice in any app to save the selected text, or what you copied in the last 2 minutes, as a thought. You can record your own shortcut instead.
- When you copy an image or save a screenshot, an offer appears at the edge of the screen. Click it, or press your capture key, to keep the image.
- Type a thought and press Return, paste an image with ⌘V, or drop text, images and files on the panel.
- Search with ⌘F, including the text inside screenshots.
- Copy, mark done, delete, preview, open the original and show in Finder, with a key or from the ⌘K menu. Copy, mark done and delete work on many thoughts at once.
- ⌘Z undoes a delete, Clear done, marking done and a saved edit.
- Each thought is a Markdown file in a folder you choose. Edit a file in any editor and the panel shows the change.
- The `thoughts` command line tool and an MCP server read and write the same folder.
- "Add to Thoughts" in the Share menu of other apps.
- Thoughts checks for updates once a day. Install it with Homebrew or from the releases page.

# Changelog

This file lists what changes in each version of Thoughts. A minor version, like 1.1, adds features. A patch version, like 1.0.1, only fixes bugs.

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

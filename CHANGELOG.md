# Changelog

## v0.1.1

**Open at login** now follows the Homebrew formula across upgrades. Psst uses Homebrew’s stable app path so removing the previous version no longer breaks automatic launch.

If you enabled this setting in the 0.1.0 formula, turn it on again in Psst Settings after upgrading. Cask users don’t need to change anything.

- Added a regression test that removes the old version and checks the login path.
- Updated the README with an animated introduction, a launcher screenshot, and instructions for both Homebrew installs.

## v0.1.0

First release of Psst for macOS 27 and later.

- Launch apps, switch to running apps, and open System Settings panes from the keyboard.
- Search by abbreviation and bring repeated choices to the top of the results.
- Customize the global shortcut, layout, and appearance with system and Catppuccin themes.
- Optionally keep up to 50 text clips on your Mac. Clipboard history is off by default.

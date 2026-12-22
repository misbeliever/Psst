# Changelog

## v0.1.3

- **Switch** now asks a running app to reopen, as clicking it in the Dock does, so an app with no open windows can show one.
- System Settings panes, Psst Settings, and Clipboard History now learn from your picks, like apps do.

## v0.1.2

**Upgrading from 0.1.0 or 0.1.1?** Quit Psst before upgrading, then run `psst` for the Homebrew formula or open Psst from Applications for the cask. macOS may ask you to choose **Open Anyway** again for the prebuilt app.

- Starting with 0.1.2, a running formula install switches to the new build on future upgrades. A closed app stays closed. Updating unrelated packages won’t retry a failed restart.
- The formula and cask now have separate app IDs so a cask upgrade won’t quit the new formula build. Both keep your existing settings and clipboard history.
- Settings detects a broken Homebrew login item. Turn **Open at login** back on to repair it.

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

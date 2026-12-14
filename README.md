<p align="center">
  <img src="Resources/MidnightPeek.png" alt="" width="88">
</p>

<h1 align="center">Psst</h1>

<p align="center">
  A quiet keyboard launcher for macOS.
</p>

<p align="center">
  <img src="Resources/screenshots/launcher-mocha.png" alt="Psst showing apps that match “st” in the Mocha theme" width="600">
</p>

Press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Space</kbd>, type a few letters, then press <kbd>Return</kbd> to open an app or a System Settings pane. If the app is already running, Psst switches to it.

Try `trml` for Terminal or `disp` for [Displays](Resources/screenshots/launcher-frappe-settings.png). Psst remembers which results you pick for each search.

## Make it yours

Press <kbd>⌘</kbd> <kbd>,</kbd> to open [Settings](Resources/screenshots/settings-mocha.png). Change the shortcut, switch to [compact mode](Resources/screenshots/launcher-latte-compact.png), or choose a Catppuccin theme.

Clipboard history is off by default. Turn it on to keep up to 50 text clips on your Mac and recall them with <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>V</kbd>.

## Install

The Homebrew cask will be available with the first public release for Apple silicon Macs running macOS 27 or later.

```sh
brew install --cask misbeliever/tap/psst
open -a Psst
```

Update with `brew upgrade --cask psst`.

### Build from source

Requires macOS 27 or later and the Xcode Command Line Tools.

```sh
./build.sh
open build/Psst.app
```

Run `./test.sh` for self-checks and the search benchmark.

[Changelog](CHANGELOG.md) · [Design](DESIGN.md) · [Roadmap](ROADMAP.md) · [GPL-3.0-only](LICENSE) · [Branding](NOTICE)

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

Requires an Apple silicon Mac running macOS 27 or later. Choose one Homebrew install.

### Build locally

With the Xcode Command Line Tools installed, Homebrew compiles Psst on your Mac.

```sh
brew install --formula misbeliever/tap/psst
psst
```

Run `psst` to launch it from Homebrew’s directory. Update with `brew upgrade --formula psst`.

### Download the app

The cask installs the prebuilt app in Applications.

```sh
brew install --cask misbeliever/tap/psst
open -a Psst
```

Psst isn't notarized by Apple. If macOS says **“Psst.app” Not Opened**, follow the steps below.

<details>
<summary>Open Psst for the first time</summary>

<img src="Resources/screenshots/first-launch.png" alt="macOS says Apple could not verify Psst.app and offers Move to Trash or Done" width="278">

Only continue if you trust the copy you installed from this tap or the [official releases](https://github.com/misbeliever/Psst/releases).

1. Click **Done**.
2. Open **System Settings → Privacy & Security** and scroll down to **Security**.
3. Click **Open Anyway** beside Psst and confirm.

If the button is missing, try opening Psst again, then return to Privacy & Security. [Apple’s guide](https://support.apple.com/en-us/102445) explains when to allow an exception.

</details>

Update with `brew upgrade --cask psst`.

### Development

Requires macOS 27 or later and the Xcode Command Line Tools.

```sh
git clone https://github.com/misbeliever/Psst.git
cd Psst
./build.sh
open build/Psst.app
```

Run `./test.sh` for self-checks and the search benchmark.

[Changelog](CHANGELOG.md) · [Design](DESIGN.md) · [Roadmap](ROADMAP.md) · [GPL-3.0-only](LICENSE) · [Branding](NOTICE)

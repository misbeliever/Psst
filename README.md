<p align="center">
  <img src="Resources/psst.svg" width="100%" alt="Psst — a quiet keyboard launcher for macOS. Type disp for Displays or trml for Terminal.">
</p>

<p align="center">
  <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Space</kbd> → Type a few letters → <kbd>Return</kbd>
</p>

<p align="center">
  Open an app, switch to a running one, or jump straight to System Settings.<br>
  Psst remembers what you pick for each search.
</p>

<p align="center">
  <img src="Resources/screenshots/launcher-mocha.png" width="560" alt="Psst in Catppuccin Mocha showing six results for “st”, with Startup Manager selected.">
</p>

<p align="center">
  <a href="Resources/screenshots/launcher-latte-compact.png">Compact mode</a> ·
  <a href="Resources/screenshots/launcher-frappe-settings.png">System Settings search</a> ·
  <a href="Resources/screenshots/settings-mocha.png">Settings</a>
</p>

## Install

Requires **macOS 27 or later** on Apple silicon.

**We recommend the Homebrew formula.** It builds Psst on your Mac using the Xcode Command Line Tools.

```sh
brew install --formula misbeliever/tap/psst
psst
```

<details>
<summary>Install the prebuilt app in Applications instead</summary>

```sh
brew install --cask misbeliever/tap/psst
open -a Psst
```

Apple hasn’t notarized the prebuilt app. macOS may ask you to choose **Open Anyway** on first launch and again after updates. Continue only if you trust the copy you installed from the tap or the [official releases](https://github.com/misbeliever/Psst/releases).

<img src="Resources/screenshots/first-launch.png" alt="macOS says Apple could not verify Psst.app and offers Move to Trash or Done" width="278">

1. Click **Done**.
2. Open **System Settings → Privacy & Security** and scroll down to **Security**.
3. Click **Open Anyway** beside Psst and confirm.

If the button is missing, try opening Psst again, then return to Privacy & Security. [Apple’s guide](https://support.apple.com/en-us/102445) explains when to allow an exception.

</details>

<details>
<summary>Update Psst</summary>

- **Formula** — Quit Psst, run `brew upgrade --formula psst`, then run `psst`.
- **Cask** — Run `brew upgrade --cask psst`. Homebrew asks a running copy of Psst to quit before replacing it. If it doesn’t reopen, run `open -a Psst`. macOS may ask for **Open Anyway** again.

If you installed the original 0.1.0 or 0.1.1 cask, quit Psst manually before your next upgrade. Automatic quitting starts with the following upgrade.

If you used **Open at login** with the 0.1.0 formula, turn it on again after upgrading. Turn it off before uninstalling to remove Psst’s login agent.

</details>

## Make it yours

Press <kbd>⌘</kbd> <kbd>,</kbd> in Psst to change the shortcut, switch layouts, or choose a Catppuccin theme.

**Clipboard history is off by default.** Enable it to keep up to 50 text clips on your Mac. Press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>V</kbd> to find one.

<details>
<summary>Build and test from source</summary>

Psst uses Swift and AppKit with no third-party dependencies. You’ll need macOS 27 or later and the Xcode Command Line Tools.

```sh
git clone https://github.com/misbeliever/Psst.git
cd Psst
./build.sh
open build/Psst.app
```

Run `./test.sh` for self-checks and the search benchmark.

</details>

---

<p align="center">
  <a href="CHANGELOG.md">Changelog</a> · <a href="DESIGN.md">Design</a> · <a href="ROADMAP.md">Roadmap</a><br>
  <a href="LICENSE">GPL-3.0-only</a> · <a href="NOTICE">Branding</a>
</p>

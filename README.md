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

Requires **macOS 26 (Tahoe) or later** on Apple silicon.

**We recommend the Homebrew formula.** It builds Psst on your Mac using the Xcode Command Line Tools.

Choose one install method. Both copies share settings and clipboard history, and running both can cause shortcut conflicts.

```sh
brew install --formula misbeliever/tap/psst
psst
```

The formula keeps Psst in Homebrew’s folder, so it doesn’t appear in Applications. To show it there, add a link once:

```sh
ln -s "$(brew --prefix psst)/libexec/Psst.app" /Applications/
```

The link always opens the installed version, so you don’t need to repeat this after updates, and macOS doesn’t ask for **Open Anyway**. If you see `File exists`, quit Psst, move the old Psst in Applications to the Trash, then run the command again.

<details>
<summary>Install the prebuilt app in Applications instead</summary>

```sh
brew install --cask misbeliever/tap/psst
open /Applications/Psst.app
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

- **Formula** — Choose **Update Psst…** from the menu bar icon (0.1.8 or later). Homebrew builds the new version in about half a minute, and Psst restarts itself. Or run `brew upgrade --formula psst` in Terminal. A running Psst switches to the new build automatically. If Psst was closed, it stays closed. The Applications link needs no changes.
- **Cask** — Run `brew upgrade --cask psst`. Homebrew asks a running copy of Psst to quit before replacing it. If it doesn’t reopen, run `open /Applications/Psst.app`. macOS may ask for **Open Anyway** again.

**Upgrading from 0.1.0 or 0.1.1?** Quit Psst manually before upgrading. If both copies are running, quit both. After upgrading, run `psst` for the formula or open Psst from Applications for the cask.

If you used **Open at login** with the 0.1.0 formula, turn it on again after upgrading. Turn it off before uninstalling either version to remove Psst’s login agent. If you added the Applications link, move it to the Trash too. To also remove saved clipboard history, run `brew uninstall --zap psst` or delete `~/Library/Application Support/Psst`.

</details>

## Make it yours

Press <kbd>⌘</kbd> <kbd>,</kbd> in Psst to change the shortcut, switch layouts, or choose a Catppuccin theme.

Press <kbd>⌘</kbd> <kbd>K</kbd> on an app or System Settings pane for **Actions**. Pin it with <kbd>⌘</kbd> <kbd>P</kbd> or give it an alias like `term` for Ghostty. An exact alias comes first. To undo **Hide from Search**, press <kbd>⌘</kbd> <kbd>K</kbd> and choose **Show Hidden App**.

**Clipboard history is off by default.** Enable it to keep up to 50 text clips on your Mac. Press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>V</kbd> to find one, and <kbd>→</kbd> to expand a long one. **Clear on lock** deletes them all whenever your Mac locks.

<details>
<summary>What stays out of clipboard history?</summary>

Psst checks new clips locally for common API token and private key formats. It can’t recognize every secret. In **Settings → Clipboard History → Exclude…**, choose apps to ignore or select **Allow** to remove an exclusion.

Psst uses the clipboard’s source when available and otherwise checks the frontmost app. Switching apps quickly can make that fallback inaccurate. Exclusions apply to future copies. Use **Clear** to delete existing history.

</details>

<details>
<summary>Build and test from source</summary>

Psst uses Swift and AppKit with no third-party dependencies. You’ll need macOS 26 or later and the Xcode Command Line Tools.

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

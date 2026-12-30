# Changelog

## v0.1.9

- Press **⌘K** on a search result to see its actions. Hold **⌘** for a reminder in the footer.
- Pin apps and System Settings panes with **⌘P**. Favorites appear first before you type.
- Set a custom alias to put a result first when you type that exact alias.
- Hide unwanted apps from search. **⌘K → Show Hidden App** brings them back, even from an empty list.
- Clipboard History skips recognizable API tokens and private keys. Use **Settings → Clipboard History → Exclude…** to skip future copies from selected apps.

## v0.1.8

- New **Update Psst…** in the menu bar menu for Homebrew formula installs. One click asks Homebrew for the latest version and restarts Psst when it’s ready, with no Terminal and no **Open Anyway**. Psst only checks when you click it.
- Press **→** in Clipboard History to expand the selected clip and read all of it, and **←** to go back. **↑**/**↓** move between clips while expanded, and **Page Up**/**Page Down** (**fn ↑**/**fn ↓**) scroll long ones.
- New **Clear on lock** option in Settings deletes your clipboard history when your Mac locks, switches user, logs out, restarts or shuts down. It’s off by default.
- The **Window mode** selection in Settings now slides smoothly between **Expanded** and **Compact**, with a softer, raised look. It respects Reduce Motion.

## v0.1.7

- Multi-word queries now match alternate app names and System Settings aliases (such as `sys pref` for **System Settings**), and matched alternate names appear in app row subtitles.
- Holding a modifier reveals contextual footer actions while keeping the default view calm: **⌘** shows **⌘Q Quit** (or **⌘1–6 Jump**) and **⌘↵ Reveal in Finder**; **⌥** shows **⌥↵ Copy Path** (or **Copy URL** for System Settings panes).
- Added **⌘↵** to reveal the selected app in Finder and **⌥↵** to copy its path (or a System Settings pane URL).
- Added an inline, scrollable Clipboard History preview opened with **⌘Y** or **Space** (when the search field is empty); **Esc** closes the preview without leaving Clipboard History, and arrow keys update it live.
- Replaced single-level folder monitors with recursive `FSEvents` watching so nested app installs and removals update without 30-second periodic rescans, and moved clipboard history and launcher history writes off the main thread.
- On first launch, Psst opens quietly once with a subtle **Press [shortcut] anytime** hint, shows the active global shortcut in the menu bar (**Open Psst (…)**), and adds **Reset Window Position** to return to cursor-display centering.
- Accessibility and craft polish: Full Keyboard Access Tab/Space/focus-ring support on launcher buttons, decorative hint and glyph cells hidden from VoiceOver, `accessibilityTitleUIElement` links and **←**/**→** swatch navigation in Settings, non-color-only semantic status icons in Settings, and side-by-side Settings/preview placement on narrower screens.

## v0.1.6

- Pressing **⌘Q** while the launcher is open now quits the selected running app instead of quitting Psst, and **⌘W** cleanly dismisses the panel.
- Pressing **Esc** while composing text with an input method no longer exits Clipboard History or clears your search.
- Turning **Open at login** off no longer gets stuck when macOS refuses to remove an obsolete login item.
- Shortcut recording now catches real system shortcut conflicts before saving and blocks bare **⌘** commands like **⌘Q**, **⌘W**, and **⌘C**, while keeping simple shortcuts like **⌃Space**, **⌥Space**, and **⌘Space** working.
- VoiceOver now announces the selected result as you move with the arrow keys, along with empty states, errors, and shortcut recording prompts.
- Background process exits no longer wake the launcher to rescan running apps, symlinked app updates refresh running state reliably, and release builds now enable Hardened Runtime and clean up launch agents, preferences, and saved clipboard history (`~/Library/Application Support/Psst`) on `brew uninstall --zap`.
- Improved search matching: acronym and digit word boundaries (`VSCode`, `PDFViewer`, `LogicPro2`), single-transposition typo tolerance for 4+ character queries (`safrai`, `temrinal`) with match highlighting, alternate/English app names (`iCal`, `System Preferences`), and Xcode tools discovery.
- Ranking now uses 14-day half-life frecency with forward prefix transfer (`sl` helps `sla`), a strictly ordered comparator, and protects prefix matches from a single accidental click; System Settings alias hits explain the matched alias and hide **Battery** on Macs without an internal battery.
- Clipboard History now atomically writes clips to a private `0600` backup-excluded file in Application Support (only clearing legacy defaults after a successful write), pauses polling during sleep/lock, filters password managers and remote clipboard, promotes reused clips to the top, and windows long-clip previews right around the match.
- App icons rasterize and scale off the main thread (keyed by layout size), app folders watch for installs/removals via `DispatchSource`, keyboard shortcuts match characters so non-QWERTY layouts (AZERTY/Dvorak) behave properly, and visual/ergonomic polish covers continuous squircle rims, non-clipping Settings swatches, single-line shortcut recording status, `.statusBar` panel level, direct-clipboard `Esc`, viewport-synced `⌘1`–`⌘6` badges, and Reduce Transparency / Reduce Motion / Increase Contrast parity.
- Psst now supports **macOS 26 (Tahoe)** and later (down from macOS 27).

## v0.1.5

- VoiceOver can now find and press the **Open**, **Clipboard History** and Settings buttons in the launcher, and says which apps are running.
- Text is easier to read in every theme, including matched letters with a yellow, green or orange accent color.
- **Increase Contrast** now makes the selected row clearer, with a strong outline and a solid background. Before, it made the text harder to read.
- Changes to Increase Contrast, Reduce Motion, Reduce Transparency and the accent color apply right away. Turning on Reduce Motion no longer hides the selected row.
- The smallest text is slightly larger, and the footer no longer repeats the Clipboard shortcut shown at the top.
- Expanded mode now shows a quiet `↵` marker on the selected row instead of repeating the footer’s **Open** / **Switch** action badge.
- The **Change…** and **Clear** buttons in Settings now match the active theme instead of using stock macOS button styling. They and **Window mode** stay readable when Settings isn’t the active window.
- Tightened selected-row corner radii to stay concentric with the launcher panel, and widened Settings theme swatch spacing so labels don’t crowd.
- Matched letters now stand out more clearly against unmatched characters while searching, and nested app folders use consistent `Applications · Folder` subtitles.

## v0.1.4

- Safari now appears even when it isn’t running. Keychain Access and other macOS utilities are listed too.
- Deleted apps no longer appear in results. If an app disappears while the list is open, Psst tells you instead of showing a macOS error.
- Clicking a result keeps your typing in the search field.
- **Switch** and the running dot stay correct when apps open or quit while Psst is hidden.
- System theme text stays readable when macOS changes between light and dark.
- If your global shortcut can’t be registered at launch, Psst opens Settings so you can choose another.
- **Open at login** works again after an update instead of failing with “Operation not permitted”. If it shows as off after this update, turn it on once more. Later updates keep it on.
- Holding Return no longer risks opening a second result.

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

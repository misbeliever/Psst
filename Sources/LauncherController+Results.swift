import AppKit
import Carbon.HIToolbox

extension Launcher {
    private static let quickLaunchKeyCodes: [UInt16] = [
        UInt16(kVK_ANSI_1), UInt16(kVK_ANSI_2), UInt16(kVK_ANSI_3),
        UInt16(kVK_ANSI_4), UInt16(kVK_ANSI_5), UInt16(kVK_ANSI_6)
    ]

    var firstVisibleShortcutRow: Int {
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return 0 }
        let first = visible.location
        let rect = table.rect(ofRow: first)
        if rect.midY < table.visibleRect.minY, first + 1 < results.count {
            return first + 1
        }
        return first
    }

    @objc func resultScrollBoundsChanged() {
        let anchor = firstVisibleShortcutRow
        guard anchor != lastShortcutAnchorRow else { return }
        lastShortcutAnchorRow = anchor
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return }
        let range = visible.location..<(visible.location + visible.length)
        table.reloadData(forRowIndexes: IndexSet(integersIn: range), columnIndexes: IndexSet(integer: 0))
    }

    func handleFlagsChanged(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags != activeModifierFlags else { return }
        activeModifierFlags = flags
        updateFooterForCurrentState()
    }

    func handlePanelKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let isReturn = event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)
        if isReturn {
            if (search.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
            if modifiers.isEmpty {
                // Holding Return must not open the next result after the list changes.
                if !event.isARepeat { openSelection() }
                return true
            }
            if modifiers == .command {
                if !event.isARepeat { revealSelectionInFinder() }
                return true
            }
            if modifiers == .option {
                if !event.isARepeat { copySelectionPath() }
                return true
            }
        }
        if modifiers == .command {
            let key = event.charactersIgnoringModifiers?.lowercased()
            if !showingClipboard, key == "k" || key == "p" {
                if (search.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
                if !event.isARepeat {
                    if key == "k" { showActions() } else { toggleFavorite() }
                }
                return true
            }
            if key == "q" {
                if !event.isARepeat { quitSelection() }
                return true
            }
            if key == "w" {
                if !event.isARepeat { dismiss() }
                return true
            }
            if !event.isARepeat {
                if key == "," {
                    showSettings()
                    return true
                }
                if showingClipboard, key == "y" {
                    setClipboardPreviewOpen(!clipboardPreviewOpen)
                    return true
                }
                if let index = Self.quickLaunchKeyCodes.firstIndex(of: event.keyCode) {
                    let target = firstVisibleShortcutRow + index
                    if results.indices.contains(target) {
                        table.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
                        table.scrollRowToVisible(target)
                        openSelection()
                        return true
                    }
                }
            }
        }
        guard showingClipboard else { return false }
        if modifiers.isEmpty, event.keyCode == UInt16(kVK_Space), search.stringValue.isEmpty {
            if (search.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
            if !event.isARepeat { setClipboardPreviewOpen(!clipboardPreviewOpen) }
            return true
        }
        if modifiers.isEmpty, clipboardPreviewOpen,
           event.keyCode == UInt16(kVK_PageDown) || event.keyCode == UInt16(kVK_PageUp) {
            clipboardPreview.scrollPage(down: event.keyCode == UInt16(kVK_PageDown))
            return true
        }
        if modifiers.isEmpty, event.keyCode == UInt16(kVK_RightArrow) || event.keyCode == UInt16(kVK_LeftArrow) {
            let opens = event.keyCode == UInt16(kVK_RightArrow)
            if clipboardPreviewOpen {
                if !opens, !event.isARepeat { setClipboardPreviewOpen(false) }
                return true
            }
            // Inside the search text the arrows still move the cursor. At its end, → has nothing left to do there.
            guard opens, caretIsAtSearchEnd, results.indices.contains(table.selectedRow) else { return false }
            if !event.isARepeat { setClipboardPreviewOpen(true) }
            return true
        }
        if event.keyCode == kVK_Escape, modifiers.isEmpty {
            if (search.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
            if clipboardPreviewOpen {
                setClipboardPreviewOpen(false)
            } else if openedDirectlyInClipboard {
                dismiss()
            } else {
                setClipboardMode(false)
            }
            return true
        }
        guard event.keyCode == kVK_Delete, modifiers == .command else { return false }
        if !event.isARepeat, results.indices.contains(table.selectedRow),
           case let .clipboardEntry(text) = results[table.selectedRow] {
            let row = table.selectedRow
            clipboard.remove(text)
            if results.isEmpty {
                setClipboardPreviewOpen(false)
            } else {
                let next = min(row, results.count - 1)
                table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
                table.scrollRowToVisible(next)
                if clipboardPreviewOpen { updateClipboardPreviewContent() }
            }
        }
        return true
    }

    private var caretIsAtSearchEnd: Bool {
        guard let editor = search.currentEditor() as? NSTextView else { return search.stringValue.isEmpty }
        return !editor.hasMarkedText()
            && editor.selectedRange() == NSRange(location: (editor.string as NSString).length, length: 0)
    }

    func controlTextDidBeginEditing(_ obj: Notification) { applyFieldEditorCaretColor() }
    func controlTextDidChange(_ notification: Notification) {
        firstLaunchHintText = nil
        if clipboardPreviewOpen { setClipboardPreviewOpen(false) }
        updateResults()
    }

    @objc func clearSearch() {
        search.stringValue = ""
        panel.makeFirstResponder(search)
        applyFieldEditorCaretColor()
        updateResults()
    }

    func announce(_ message: String) {
        guard panel.isVisible, !message.isEmpty else { return }
        lastAnnouncement = message
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    func announceCurrentSelection() {
        guard results.indices.contains(table.selectedRow) else { return }
        let result = results[table.selectedRow]
        let isRunning: Bool
        if case let .application(app) = result {
            isRunning = runningApplication(for: app) != nil
        } else {
            isRunning = false
        }
        let runningSuffix = isRunning ? ", Running" : ""
        let pinned = result.historyKey.map(choices.pins.contains) == true ? ", Pinned" : ""
        announce("\(result.name)\(pinned)\(runningSuffix), \(actionTitle(for: result))")
    }

    func showTransientError(_ message: String) {
        statusMessage.stringValue = message
        statusMessage.isHidden = false
        for view in hintStack.arrangedSubviews where view !== statusMessage {
            view.isHidden = true
        }
        announce(message)
    }

    func resetFooterHints() {
        statusMessage.isHidden = true
        updateFooterForCurrentState()
        updateClipboardChromeVisibility()
    }

    func updateFooterForCurrentState() {
        let row = table.selectedRow
        let selected = results.indices.contains(row) ? results[row] : nil
        openTrigger.isEnabled = selected != nil

        if let selected {
            switch selected {
            case .application:
                if activeModifierFlags == .command {
                    openTrigger.titleText = "Reveal in Finder"
                    openTrigger.keyText = "⌘↵"
                } else if activeModifierFlags == .option {
                    openTrigger.titleText = "Copy Path"
                    openTrigger.keyText = "⌥↵"
                } else {
                    openTrigger.titleText = actionTitle(for: selected)
                    openTrigger.keyText = "↵"
                }
            case .systemSetting:
                if activeModifierFlags == .option {
                    openTrigger.titleText = "Copy URL"
                    openTrigger.keyText = "⌥↵"
                } else {
                    openTrigger.titleText = "Open"
                    openTrigger.keyText = "↵"
                }
            case .settings, .clipboardHistory, .clipboardEntry:
                openTrigger.titleText = actionTitle(for: selected)
                openTrigger.keyText = "↵"
            }
        } else {
            openTrigger.titleText = showingClipboard ? "Copy" : "Open"
            openTrigger.keyText = "↵"
        }

        guard statusMessage.isHidden else { return }
        expandGroup.isHidden = true

        if let hint = firstLaunchHintText, activeModifierFlags.isEmpty, !showingClipboard {
            firstLaunchKey.text = hint
            firstLaunchHintGroup.isHidden = false
            navGroup.isHidden = true
            closeGroup.isHidden = false
            closeKey.text = "Esc"
            closeLabel.stringValue = "Close"
            return
        }

        firstLaunchHintGroup.isHidden = true
        if clipboardPreviewOpen {
            navGroup.isHidden = false
            closeGroup.isHidden = false
            navigateKey.text = "↑↓"
            navigateLabel.stringValue = "Navigate"
            closeKey.text = "←"
            closeLabel.stringValue = "Back"
            return
        }

        if activeModifierFlags == .command {
            if !showingClipboard, selected != nil || !choices.hidden.isEmpty {
                closeGroup.isHidden = false
                closeKey.text = "⌘K"
                closeLabel.stringValue = "Actions"
                navGroup.isHidden = true
                if case let .application(app) = selected {
                    let running = runningApplication(for: app) != nil
                    navGroup.isHidden = !running && results.count < 2
                    navigateKey.text = running ? "⌘Q" : "⌘1–\(min(results.count, 6))"
                    navigateLabel.stringValue = running ? "Quit" : "Jump"
                }
                return
            }
            if case .clipboardEntry = selected {
                navGroup.isHidden = false
                closeGroup.isHidden = false
                navigateKey.text = "⌘Y"
                navigateLabel.stringValue = "Preview"
                closeKey.text = "⌘⌫"
                closeLabel.stringValue = "Delete"
                return
            }
        }

        navGroup.isHidden = false
        closeGroup.isHidden = false
        if showingClipboard {
            expandGroup.isHidden = selected == nil
            navigateKey.text = "⌘⌫"
            navigateLabel.stringValue = "Delete"
            closeKey.text = "Esc"
            closeLabel.stringValue = openedDirectlyInClipboard ? "Close" : "Back"
        } else {
            navigateKey.text = "↑↓"
            navigateLabel.stringValue = "Navigate"
            closeKey.text = "Esc"
            closeLabel.stringValue = "Close"
        }
    }

    func updateResults(preservingSelection: Bool = false) {
        clearButton.isHidden = search.stringValue.isEmpty
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let keepSelection = showingClipboard || (preservingSelection && query == renderedQuery && !renderedClipboardMode)
        let selected = keepSelection && results.indices.contains(table.selectedRow) ? results[table.selectedRow] : nil
        let nextResults: [LauncherResult]
        if showingClipboard {
            nextResults = clipboard.entries.filter { query.isEmpty || $0.localizedStandardContains(query) }
                .map(LauncherResult.clipboardEntry)
        } else {
            nextResults = LauncherResult.search(query, applications: applications, history: history, choices: choices)
        }
        let dataChanged = needsTableReload || nextResults != results || query != renderedQuery
            || showingClipboard != renderedClipboardMode
        if dataChanged {
            results = nextResults
            renderedQuery = query
            renderedClipboardMode = showingClipboard
            needsTableReload = false
            lastShortcutAnchorRow = 0
            table.reloadData()
        }
        resultsWarmForEmptyAppMode = !showingClipboard && query.isEmpty && !needsTableReload
        updateSectionHeaderText()
        emptyMessage.stringValue = query.isEmpty ? "No apps found" : "No matching apps"
        if showingClipboard { emptyMessage.stringValue = query.isEmpty ? "Clipboard history is empty" : "No matching clips" }
        emptyMessage.isHidden = !results.isEmpty
        scroll.isHidden = results.isEmpty || clipboardPreviewOpen
        clipboardPreview.isHidden = !clipboardPreviewOpen || results.isEmpty
        if clipboardPreviewOpen, !results.isEmpty {
            updateClipboardPreviewContent()
        }
        if results.isEmpty {
            if panel.isVisible, emptyMessage.stringValue != lastAnnouncement {
                announce(emptyMessage.stringValue)
            }
        } else {
            lastAnnouncement = nil
        }
        // A background refresh must not wipe an error the user is still reading.
        if !preservingSelection { resetFooterHints() }

        updatePanelFrameHeight()
        if !results.isEmpty {
            let row = selected.flatMap { selection in
                results.firstIndex { $0.hasSameIdentity(as: selection) }
            } ?? 0
            suppressNextSelectionSlide = true
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
        syncSelectionPill(animated: false)
        updateSelectionAction()
    }

    func updatePanelFrameHeight() {
        var frame = panel.frame
        let layout = appearance.layout
        let baseHeight = layout.height(resultCount: results.count)
        let height = clipboardPreviewOpen ? max(baseHeight, layout == .compact ? 260 : 320) : baseHeight
        if frame.height != height || frame.width != layout.width {
            frame.origin.y += frame.height - height
            frame.size = NSSize(width: layout.width, height: height)
            if let screen = panel.screen {
                let area = screen.visibleFrame
                frame.origin.y = max(area.minY, min(frame.origin.y, area.maxY - height))
            }
            panel.lastDragOrigin = nil
            panel.setFrame(frame, display: panel.isVisible)
            if panel.isVisible { panel.invalidateShadow() }
        }
    }

    func updateClipboardPreviewContent() {
        guard clipboardPreviewOpen,
              results.indices.contains(table.selectedRow),
              case let .clipboardEntry(text) = results[table.selectedRow] else { return }
        clipboardPreview.display(text: text, summary: clipboard.summary(for: text),
                                 theme: appearance.theme, layout: appearance.layout)
    }

    func setClipboardPreviewOpen(_ open: Bool) {
        if open {
            guard showingClipboard,
                  results.indices.contains(table.selectedRow),
                  case let .clipboardEntry(text) = results[table.selectedRow] else { return }
            clipboardPreviewOpen = true
            updateClipboardPreviewContent()
            clipboardPreview.isHidden = false
            scroll.isHidden = true
            updatePanelFrameHeight()
            updateFooterForCurrentState()
            announce("Previewing clipboard entry, \(clipboard.summary(for: text))")
        } else {
            guard clipboardPreviewOpen else { return }
            clipboardPreviewOpen = false
            clipboardPreview.isHidden = true
            scroll.isHidden = results.isEmpty
            updatePanelFrameHeight()
            updateFooterForCurrentState()
            announce("Closed preview")
        }
    }

    var shouldUseFloatingSelection: Bool {
        appearance.animateSelection && !DisplayOptions.reduceMotion()
    }

    func syncSelectionPill(animated: Bool) {
        guard shouldUseFloatingSelection, results.indices.contains(table.selectedRow) else {
            selectionPill.isHidden = true
            return
        }
        if table.subviews.first !== selectionPill {
            table.addSubview(selectionPill, positioned: .below, relativeTo: nil)
        }
        let target = table.rect(ofRow: table.selectedRow).insetBy(dx: 0, dy: 2)
        guard !target.isEmpty else {
            selectionPill.isHidden = true
            return
        }
        selectionPill.move(to: target, animated: animated)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let shouldAnimate = !suppressNextSelectionSlide && panel.isVisible
        suppressNextSelectionSlide = false
        syncSelectionPill(animated: shouldAnimate)
        if clipboardPreviewOpen { updateClipboardPreviewContent() }
        updateSelectionAction()
    }

    func actionTitle(for result: LauncherResult) -> String {
        switch result {
        case let .application(app): runningApplication(for: app) != nil ? "Switch" : "Open"
        case .systemSetting, .settings, .clipboardHistory: "Open"
        case .clipboardEntry: "Copy"
        }
    }

    func updateSelectionAction() {
        updateFooterForCurrentState()
    }

    func runningApplication(for app: Application) -> NSRunningApplication? {
        runningApps.application(for: app.resolvedURL)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = LauncherResultRow()
        view.theme = appearance.theme
        view.usesFloatingSelection = shouldUseFloatingSelection
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let result = results[row]
        let cell = tableView.makeView(withIdentifier: LauncherResultCell.reuseIdentifier, owner: self)
            as? LauncherResultCell ?? LauncherResultCell(frame: .zero)
        let isSelected = tableView.selectedRow == row
        let shortcutOffset = row - firstVisibleShortcutRow
        let shortcutNumber = (0..<6).contains(shortcutOffset) ? shortcutOffset + 1 : nil
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched = query.isEmpty ? Set<Int>() : Set(result.matchedIndices(for: query))
        func subtitle(_ location: String) -> String {
            guard let key = result.historyKey else { return location }
            let prefix = choices.pins.contains(key) ? "★ " : ""
            if let alias = choices.aliases[key] { return "\(prefix)\(location) · \(alias)" }
            if !query.isEmpty, let alias = result.matchedAlias(for: query), !location.localizedCaseInsensitiveContains(alias) {
                return "\(prefix)\(location) · \(alias)"
            }
            return prefix + location
        }
        switch result {
        case let .application(app):
            let appIcon = iconStore.appIcon(for: app, size: appearance.layout.iconSize) { [weak self] url in
                guard let self else { return }
                if self.results.indices.contains(row),
                   case let .application(current) = self.results[row],
                   current.url == url {
                    self.table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
                } else if let idx = self.results.firstIndex(where: {
                    if case let .application(current) = $0 { return current.url == url }
                    return false
                }) {
                    self.table.reloadData(forRowIndexes: IndexSet(integer: idx), columnIndexes: IndexSet(integer: 0))
                }
            }
            let isRunning = runningApplication(for: app) != nil
            cell.display(name: result.name, matchedIndices: matched, location: subtitle(app.location), icon: appIcon,
                         tooltip: app.url.path, isRunning: isRunning,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case let .systemSetting(pane):
            cell.display(name: pane.name, matchedIndices: matched, location: subtitle(pane.section), icon: iconStore.paneIcon(for: pane),
                         tooltip: pane.url.absoluteString, isRunning: false,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case .settings:
            let isLight = appearance.theme.resolvedIsLight(for: panel.effectiveAppearance)
            cell.display(name: result.name, matchedIndices: matched, location: "Preferences",
                         icon: iconStore.settingsIcon(theme: appearance.theme, isLight: isLight),
                         tooltip: nil, isRunning: false, shortcutNumber: shortcutNumber,
                         isSelected: isSelected, appearance: appearance)
        case .clipboardHistory:
            cell.display(name: result.name, matchedIndices: matched, location: "Command",
                         icon: iconStore.clipboardCommandIcon, tooltip: nil, isRunning: false,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case let .clipboardEntry(text):
            let preview = LauncherResult.clipboardPreview(for: text, query: query)
            cell.display(name: preview, matchedIndices: matched, location: clipboard.summary(for: text),
                         icon: iconStore.clipboardEntryIcon, tooltip: text, isRunning: false,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        }
        return cell
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)):
            guard !textView.hasMarkedText() else { return false }
            dismiss()
        case #selector(NSResponder.insertNewline(_:)):
            guard !textView.hasMarkedText() else { return false }
            openSelection()
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            guard !results.isEmpty else { return true }
            let offset = command == #selector(NSResponder.moveDown(_:)) ? 1 : -1
            let row = min(max(table.selectedRow + offset, 0), results.count - 1)
            let changed = row != table.selectedRow
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
            if changed { announceCurrentSelection() }
        default:
            return false
        }
        return true
    }

    @objc func openSelectionFromTrigger() {
        if activeModifierFlags == .command {
            revealSelectionInFinder()
        } else if activeModifierFlags == .option {
            copySelectionPath()
        } else {
            openSelection()
        }
    }

    func revealSelectionInFinder() {
        guard results.indices.contains(table.selectedRow),
              case let .application(app) = results[table.selectedRow] else { return }
        guard app.exists else {
            applications.removeAll { $0.url == app.url }
            updateResults()
            showTransientError("\(app.name) was moved or removed")
            refreshApplications(force: true)
            return
        }
        dismiss()
        revealInFinder([app.url])
    }

    func copySelectionPath() {
        guard results.indices.contains(table.selectedRow) else { return }
        let value: String?
        switch results[table.selectedRow] {
        case let .application(app): value = app.url.path
        case let .systemSetting(pane): value = pane.url.absoluteString
        default: value = nil
        }
        guard let value else { return }
        if copyPathToPasteboard(value) {
            dismiss()
        } else {
            showTransientError("Couldn’t copy path")
        }
    }

    @objc func openSelection() {
        guard pendingLaunchID == nil, results.indices.contains(table.selectedRow) else { return }
        let selected: Application
        let result = results[table.selectedRow]
        let query = search.stringValue
        switch result {
        case let .application(app): selected = app
        case let .systemSetting(pane):
            dismiss()
            if NSWorkspace.shared.open(pane.url) {
                recordPick(result, query: query)
            } else {
                if !panel.isVisible { toggleFromMenu() }
                showTransientError("Couldn’t open \(pane.name)")
            }
            return
        case .settings:
            recordPick(result, query: query)
            showSettings()
            return
        case .clipboardHistory:
            recordPick(result, query: query)
            openClipboard()
            return
        case let .clipboardEntry(text):
            if clipboard.copy(text) { dismiss() }
            else { showTransientError("Couldn’t copy this entry") }
            return
        }
        guard selected.exists else {
            // Removed since the last scan. Drop it here so macOS doesn't show its own error, then look for its new place.
            applications.removeAll { $0.url == selected.url }
            updateResults()
            showTransientError("\(selected.name) was moved or removed")
            refreshApplications(force: true)
            return
        }
        dismiss()
        // Running apps go through openApplication too: it sends the reopen event a Dock click does,
        // so an app with no open windows can show one.
        let launchID = UUID()
        pendingLaunchID = launchID
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        launchApplication(selected.url, configuration) { error in
            DispatchQueue.main.async {
                self.finishLaunch(launchID, app: selected, query: query, error: error)
            }
        }
    }

    func finishLaunch(_ id: UUID, app: Application, query: String, error: Error?) {
        let isCurrent = pendingLaunchID == id
        if isCurrent { pendingLaunchID = nil }
        guard let error else {
            recordPick(.application(app), query: query)
            return
        }
        guard isCurrent else { return }
        if !panel.isVisible { toggleFromMenu() }
        search.stringValue = query
        updateResults()
        showTransientError(error.localizedDescription)
    }

    func recordPick(_ result: LauncherResult, query: String) {
        history.record(result, for: query)
        resultsWarmForEmptyAppMode = false
        if !panel.isVisible { scheduleOffscreenPrepare() }
        PreferencesStore.saveHistory(history)
    }
}

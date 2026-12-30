import AppKit

extension Launcher {
    private enum Action: Int {
        case open, reveal, copyPath, quit, pin, alias, hide
    }

    func actionsMenu() -> NSMenu {
        let menu = NSMenu(title: "Actions")
        if results.indices.contains(table.selectedRow) {
            let result = results[table.selectedRow]
            func row(_ title: String, _ action: Action, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) {
                let item = menu.addItem(withTitle: title, action: #selector(performAction(_:)), keyEquivalent: key)
                item.keyEquivalentModifierMask = mods
                item.target = self
                item.tag = action.rawValue
                item.representedObject = result
            }
            row(actionTitle(for: result), .open, "\r", [])
            switch result {
            case let .application(app):
                row("Reveal in Finder", .reveal, "\r")
                row("Copy Path", .copyPath, "\r", .option)
                if runningApplication(for: app) != nil { row("Quit \(app.name)", .quit, "q") }
            case .systemSetting:
                row("Copy URL", .copyPath, "\r", .option)
            default: break
            }
            if let key = result.historyKey, result.isCustomizable {
                menu.addItem(.separator())
                row(choices.pins.contains(key) ? "Unpin" : "Pin to Favorites", .pin, "p")
                row(choices.aliases[key] == nil ? "Set Alias…" : "Edit Alias…", .alias)
                if case .application = result { row("Hide from Search", .hide) }
            }
        }
        if !choices.hidden.isEmpty {
            if menu.numberOfItems > 0 { menu.addItem(.separator()) }
            let hidden = NSMenu(title: "Hidden Apps")
            for path in choices.hidden.sorted() {
                let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                let item = hidden.addItem(withTitle: name, action: #selector(restoreApp(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = path
                item.toolTip = path
            }
            menu.addItem(withTitle: "Show Hidden App", action: nil, keyEquivalent: "").submenu = hidden
        }
        return menu
    }

    func showActions() {
        let menu = actionsMenu()
        guard menu.numberOfItems > 0 else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: openTrigger.bounds.maxX - menu.size.width,
                                                y: openTrigger.bounds.midY), in: openTrigger)
        activeModifierFlags = NSEvent.modifierFlags.intersection([.command, .option, .control, .shift])
        updateFooterForCurrentState()
    }

    @objc private func restoreApp(_ item: NSMenuItem) {
        guard let path = item.representedObject as? String else { return }
        choices.hidden.remove(path)
        choicesChanged()
    }

    @objc private func performAction(_ item: NSMenuItem) {
        // An app refresh can change the selected row while the menu is tracking.
        guard let action = Action(rawValue: item.tag), let result = item.representedObject as? LauncherResult,
              results.indices.contains(table.selectedRow), results[table.selectedRow] == result else { return }
        switch action {
        case .open: openSelection()
        case .reveal: revealSelectionInFinder()
        case .copyPath: copySelectionPath()
        case .quit: quitSelection()
        case .pin: toggleFavorite()
        case .alias: editAlias(for: result)
        case .hide:
            guard case let .application(app) = result else { return }
            choices.hide(app.path)
            choicesChanged()
        }
    }

    func quitSelection() {
        guard results.indices.contains(table.selectedRow), case let .application(app) = results[table.selectedRow],
              let running = runningApplication(for: app) else { return }
        _ = terminateApplication(running)
    }

    func toggleFavorite() {
        guard results.indices.contains(table.selectedRow) else { return }
        let result = results[table.selectedRow]
        guard result.isCustomizable, let key = result.historyKey else { return }
        choices.togglePin(key)
        choicesChanged()
        announce(choices.pins.contains(key) ? "Pinned \(result.name)" : "Unpinned \(result.name)")
    }

    private func editAlias(for result: LauncherResult) {
        guard let key = result.historyKey else { return }
        dismiss()
        let alert = NSAlert()
        alert.messageText = "Alias for \(result.name)"
        alert.informativeText = "Type the alias in Psst to put this result first. Leave it blank to remove it."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = choices.aliases[key] ?? ""
        field.setAccessibilityLabel("Search alias")
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        while alert.runModal() == .alertFirstButtonReturn {
            if choices.setAlias(field.stringValue, for: key) {
                choicesChanged()
                return
            }
            alert.informativeText = "Choose a unique, single-line alias of up to 40 characters."
        }
    }

    private func choicesChanged() {
        PreferencesStore.saveChoices(choices)
        needsTableReload = true
        resultsWarmForEmptyAppMode = false
        updateResults(preservingSelection: true)
    }
}

private extension LauncherResult {
    var isCustomizable: Bool {
        switch self {
        case .application, .systemSetting: true
        default: false
        }
    }
}

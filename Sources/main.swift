import AppKit
import Carbon.HIToolbox

struct Application {
    let name: String
    let url: URL

    static func installed() -> [Application] {
        let manager = FileManager.default
        // shortcut: standard application folders and running apps, use Spotlight if custom install locations matter
        let directories = ["/Applications", "/System/Applications", "/System/Library/CoreServices",
                           manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        var urls = Set<URL>()
        for directory in directories {
            guard let folders = manager.enumerator(at: URL(fileURLWithPath: directory),
                                             includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in folders {
                guard url.pathExtension.lowercased() == "app" else { continue }
                if directory.hasSuffix("CoreServices"), url.lastPathComponent != "Finder.app" { continue }
                folders.skipDescendants()
                urls.insert(url.standardizedFileURL)
            }
        }
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }.compactMap(\.bundleURL)
        urls.formUnion(running.map(\.standardizedFileURL))
        return urls.filter { $0 != Bundle.main.bundleURL.standardizedFileURL }.map { url in
            let name = manager.displayName(atPath: url.path)
            return Application(name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, url: url)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func rank(for query: String) -> Int {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        guard let range = name.range(of: query, options: options) else { return 3 }
        if range == name.startIndex..<name.endIndex { return 0 }
        return range.lowerBound == name.startIndex ? 1 : 2
    }
}

final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class Launcher: NSObject, NSApplicationDelegate, NSSearchFieldDelegate, NSTableViewDataSource,
                      NSTableViewDelegate, NSWindowDelegate {
    private let panel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 530, height: 314),
                                      styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
    private let search = NSSearchField()
    private let table = NSTableView()
    private let feedback = NSTextField(labelWithString: "")
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var applications: [Application] = []
    private var results: [Application] = []
    private var hotKey: EventHotKeyRef?
    private var hotKeyID: UInt32 = 0
    private var shortcut = UserDefaults.standard.data(forKey: "launcherShortcut")
        .flatMap { try? JSONDecoder().decode(LauncherShortcut.self, from: $0) } ?? .standard
    private lazy var settings = ShortcutSettings { [weak self] in self?.setShortcut($0) ?? false }
    private var eventHandler: EventHandlerRef?
    private var refreshing = false
    private var opening = false
    private let measure = CommandLine.arguments.contains("--measure")

    func applicationDidFinishLaunching(_ notification: Notification) {
        configurePanel()
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [
            ("Cut", #selector(NSText.cut(_:)), "x"),
            ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a")
        ] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let mainMenu = NSMenu()
        let appMenu = NSMenu(title: "Psst")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "Quit Psst", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu

        statusItem.button?.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Psst")
        let menu = NSMenu()
        let open = menu.addItem(withTitle: "Open Psst", action: #selector(toggleFromMenu), keyEquivalent: "")
        open.target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Psst", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handlerStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let launcher = Unmanaged<Launcher>.fromOpaque(context).takeUnretainedValue()
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.id == launcher.hotKeyID else { return OSStatus(eventNotHandledErr) }
            launcher.toggle(receivedAt: GetEventTime(event))
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        if handlerStatus == noErr { _ = registerShortcut(shortcut) }
        refreshApplications()
    }

    private func registerShortcut(_ candidate: LauncherShortcut) -> Bool {
        guard eventHandler != nil else { return false }
        let nextID = hotKeyID == 1 ? UInt32(2) : UInt32(1)
        var replacement: EventHotKeyRef?
        let status = RegisterEventHotKey(candidate.keyCode, candidate.modifiers,
                                         EventHotKeyID(signature: 0x514C4E43, id: nextID),
                                         GetApplicationEventTarget(), 0, &replacement)
        guard status == noErr, let replacement else { return false }
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = replacement
        hotKeyID = nextID
        return true
    }

    private func setShortcut(_ candidate: LauncherShortcut) -> Bool {
        if hotKey != nil, candidate.keyCode == shortcut.keyCode, candidate.modifiers == shortcut.modifiers {
            return true
        }
        guard let data = try? JSONEncoder().encode(candidate), registerShortcut(candidate) else { return false }
        shortcut = candidate
        UserDefaults.standard.set(data, forKey: "launcherShortcut")
        return true
    }

    @objc private func showSettings() {
        dismiss()
        settings.show(shortcut: shortcut, isRegistered: hotKey != nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isVisible { toggleFromMenu() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    private func configurePanel() {
        panel.title = "Psst"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        panel.delegate = self

        search.placeholderString = "Search apps"
        search.setAccessibilityLabel("Search apps")
        search.delegate = self
        search.sendsSearchStringImmediately = true
        search.controlSize = .large

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("App"))
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.rowHeight = 28
        table.style = .inset
        table.setAccessibilityLabel("Applications")
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false

        feedback.textColor = .secondaryLabelColor
        feedback.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [search, scroll, feedback])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = panel.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
            search.widthAnchor.constraint(equalTo: stack.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            feedback.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    @objc private func toggleFromMenu() { toggle(receivedAt: GetCurrentEventTime()) }

    private func toggle(receivedAt: EventTime) {
        if panel.isVisible {
            dismiss()
            return
        }
        search.stringValue = ""
        updateResults()
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2,
                                          y: area.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
        panel.displayIfNeeded()
        if measure {
            let elapsed = (GetCurrentEventTime() - receivedAt) * 1_000
            print(String(format: "panel_ready_ms=%.2f key=%@ focused=%@", elapsed,
                         panel.isKeyWindow ? "yes" : "no",
                         search.currentEditor() != nil && search.currentEditor() === panel.firstResponder ? "yes" : "no"))
            fflush(stdout)
        }
        refreshApplications()
    }

    func windowDidResignKey(_ notification: Notification) { panel.orderOut(nil) }

    private func dismiss() {
        panel.orderOut(nil)
    }

    private func refreshApplications() {
        guard !refreshing else { return }
        refreshing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let applications = Application.installed()
            DispatchQueue.main.async {
                self.refreshing = false
                guard applications.map(\.url) != self.applications.map(\.url) ||
                    applications.map(\.name) != self.applications.map(\.name) else { return }
                self.applications = applications
                if self.panel.isVisible { self.updateResults() }
            }
        }
    }

    func controlTextDidChange(_ notification: Notification) { updateResults() }

    private func updateResults() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        results = query.isEmpty ? applications : applications
            .map { ($0, $0.rank(for: query)) }
            .filter { $0.1 < 3 }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
        table.reloadData()
        feedback.stringValue = results.isEmpty
            ? (query.isEmpty ? "No apps found" : "No matching apps")
            : "↑↓ Select    ↩ Open    Esc Close"
        if !results.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let app = results[row]
        let label = NSTextField(labelWithString: app.name)
        label.font = .systemFont(ofSize: 14)
        label.toolTip = app.url.path
        return label
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
        case #selector(NSResponder.insertNewline(_:)):
            openSelection()
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            guard !results.isEmpty else { return true }
            let offset = command == #selector(NSResponder.moveDown(_:)) ? 1 : -1
            let row = min(max(table.selectedRow + offset, 0), results.count - 1)
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        default:
            return false
        }
        return true
    }

    @objc private func openSelection() {
        guard !opening, results.indices.contains(table.selectedRow) else { return }
        let selected = results[table.selectedRow]
        let query = search.stringValue
        dismiss()
        let running = NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.standardizedFileURL == selected.url
        }
        if let running, running.activate(options: []) { return }
        opening = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: selected.url, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                self.opening = false
                if let error {
                    if !self.panel.isVisible { self.toggleFromMenu() }
                    self.search.stringValue = query
                    self.updateResults()
                    self.feedback.stringValue = error.localizedDescription
                }
            }
        }
    }
}

if CommandLine.arguments.contains("--self-check") {
    let app = Application(name: "Café Notes", url: URL(fileURLWithPath: "/Café Notes.app"))
    precondition(app.rank(for: "CAFE NOTES") == 0)
    precondition(app.rank(for: "cafe") == 1)
    precondition(app.rank(for: "notes") == 2)
    precondition(app.rank(for: "mail") == 3)
    precondition(LauncherShortcut.standard.displayName == "⌃⌥Space")
    let shortcutData = try JSONEncoder().encode(LauncherShortcut.standard)
    let restored = try JSONDecoder().decode(LauncherShortcut.self, from: shortcutData)
    precondition(restored == .standard)
    print("Search and shortcut checks passed")
} else {
    let launcher = Launcher()
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.delegate = launcher
    NSApplication.shared.run()
}

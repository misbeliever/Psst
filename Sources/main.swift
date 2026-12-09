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

    var location: String {
        let folder = url.deletingLastPathComponent()
        if folder.path == "/Applications" { return "Applications" }
        if folder.path == "/System/Applications" { return "macOS · Applications" }
        if folder.path.hasPrefix("/System/Applications/") { return "macOS · \(folder.lastPathComponent)" }
        return (folder.path as NSString).abbreviatingWithTildeInPath
    }
}

final class LauncherPanel: NSPanel {
    var lastDragOrigin: NSPoint?
    var handleKey: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { orderOut(sender) }
    override func performClose(_ sender: Any?) { orderOut(sender) }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handleKey?(event) == true { return }
        if event.type == .leftMouseDown, let contentView, let container = contentView.superview {
            let point = container.convert(event.locationInWindow, from: nil)
            if let hit = contentView.hitTest(point), Self.isDragSurface(hit) {
                lastDragOrigin = frame.origin
                performDrag(with: event)
                return
            }
        }
        super.sendEvent(event)
    }

    static func isDragSurface(_ hit: NSView) -> Bool {
        var view: NSView? = hit
        while let current = view {
            if let field = current as? NSTextField {
                if field.isEditable || field.isSelectable { return false }
            } else if current is NSControl || current is NSTextView || current is NSScrollView {
                return false
            }
            view = current.superview
        }
        return true
    }

    static func restoredOrigin(topLeft: NSPoint, size: NSSize, in area: NSRect) -> NSPoint {
        NSPoint(x: max(area.minX, min(topLeft.x, area.maxX - size.width)),
                y: max(area.minY, min(topLeft.y, area.maxY) - size.height))
    }
}

final class Launcher: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSTableViewDataSource,
                      NSTableViewDelegate, NSWindowDelegate {
    private let panel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 590, height: 406),
                                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let search = NSTextField()
    private let searchIcon = NSImageView()
    private let glass = NSGlassEffectView()
    private let searchContent = NSView()
    private lazy var searchLeading = searchIcon.leadingAnchor.constraint(equalTo: searchContent.leadingAnchor)
    private lazy var searchTrailing = searchContent.trailingAnchor.constraint(equalTo: clearButton.trailingAnchor)
    private lazy var searchIconGap = search.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor)
    private lazy var searchIconWidth = searchIcon.widthAnchor.constraint(equalToConstant: 22)
    private lazy var searchCenter = search.centerYAnchor.constraint(equalTo: searchContent.centerYAnchor)
    private var panelInsets: [NSLayoutConstraint] = []
    private let surface = LauncherSurface()
    private lazy var headerHeight = glass.heightAnchor.constraint(equalToConstant: appearance.layout.searchHeight)
    private var appearance = LauncherAppearance(defaults: .standard)
    private let clearButton = NSButton()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let emptyMessage = NSTextField(labelWithString: "")
    private let feedback = NSTextField(labelWithString: "↑↓  Navigate    Esc  Close")
    private let openButton = NSButton(title: "Open  ↵", target: nil, action: nil)
    private let resultArea = NSView()
    private let footer = NSView()
    private let panelStack = NSStackView()
    private lazy var footerHeight = footer.heightAnchor.constraint(equalToConstant: appearance.layout.footerHeight)
    private lazy var bottomInset = surface.bottomAnchor.constraint(equalTo: panelStack.bottomAnchor)
    private lazy var topInset = panelStack.topAnchor.constraint(equalTo: surface.topAnchor)
    private let icons = NSCache<NSURL, NSImage>()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var applications: [Application] = []
    private var results: [LauncherResult] = []
    private var hotKey: EventHotKeyRef?
    private var hotKeyID: UInt32 = 0
    private var shortcut = UserDefaults.standard.data(forKey: "launcherShortcut")
        .flatMap { try? JSONDecoder().decode(LauncherShortcut.self, from: $0) } ?? .standard
    private let clipboard = ClipboardHistory()
    private var showingClipboard = false
    private var clipboardHotKey: EventHotKeyRef?
    private lazy var settings = ShortcutSettings(update: { [weak self] in self?.setShortcut($0) ?? false },
                                                 updateAppearance: { [weak self] in self?.setAppearance($0) },
                                                 clipboard: clipboard,
                                                 updateClipboard: { [weak self] in self?.registerClipboardShortcut() ?? false })
    private var eventHandler: EventHandlerRef?
    private var refreshing = false
    private var opening = false
    private let measure = CommandLine.arguments.contains("--measure")
    private let positionKey = "launcherTopLeft"
    private static let historyKey = "launcherHistory"
    private var history = UserDefaults.standard.data(forKey: Launcher.historyKey)
        .flatMap { try? JSONDecoder().decode(LauncherHistory.self, from: $0) } ?? LauncherHistory()

    func applicationDidFinishLaunching(_ notification: Notification) {
        configurePanel()
        clipboard.didChange = { [weak self] in
            guard let self, self.panel.isVisible, self.showingClipboard else { return }
            self.updateResults()
        }
        clipboard.start()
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
            guard status == noErr, id.signature == 0x514C4E43 else { return OSStatus(eventNotHandledErr) }
            switch id.id {
            case launcher.hotKeyID: launcher.toggle(receivedAt: GetEventTime(event))
            case 3: launcher.openClipboard()
            default: return OSStatus(eventNotHandledErr)
            }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        if handlerStatus == noErr { _ = registerShortcut(shortcut) }
        _ = registerClipboardShortcut()
        refreshApplications()
    }

    private func registerClipboardShortcut() -> Bool {
        guard clipboard.isEnabled else {
            if let clipboardHotKey { UnregisterEventHotKey(clipboardHotKey) }
            clipboardHotKey = nil
            return false
        }
        if clipboardHotKey != nil { return true }
        guard eventHandler != nil else { return false }
        let shortcut = LauncherShortcut.clipboard
        return RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers,
                                   EventHotKeyID(signature: 0x514C4E43, id: 3),
                                   GetApplicationEventTarget(), 0, &clipboardHotKey) == noErr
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
        // Let the nonactivating launcher release keyboard focus before raising Settings.
        DispatchQueue.main.async {
            self.settings.show(shortcut: self.shortcut, isRegistered: self.hotKey != nil,
                               appearance: self.appearance, clipboardShortcutRegistered: self.clipboardHotKey != nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isVisible { toggleFromMenu() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let clipboardHotKey { UnregisterEventHotKey(clipboardHotKey) }
        clipboard.stop()
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    private func configurePanel() {
        panel.handleKey = { [weak self] event in self?.handleClipboardKey(event) ?? false }
        panel.title = "Psst"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.delegate = self
        panel.isMovable = true

        let backdrop = NSVisualEffectView()
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerCurve = .continuous
        backdrop.layer?.masksToBounds = true
        panel.contentView = backdrop

        search.placeholderString = "Search apps"
        search.setAccessibilityLabel("Search apps")
        search.delegate = self
        search.controlSize = .large
        search.font = .systemFont(ofSize: 22, weight: .medium)
        search.isBezeled = false
        search.isBordered = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.translatesAutoresizingMaskIntoConstraints = false

        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.contentTintColor = .secondaryLabelColor
        searchIcon.translatesAutoresizingMaskIntoConstraints = false
        clearButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear search")
        clearButton.contentTintColor = .secondaryLabelColor
        clearButton.isBordered = false
        clearButton.target = self
        clearButton.action = #selector(clearSearch)
        clearButton.setAccessibilityLabel("Clear search")
        clearButton.translatesAutoresizingMaskIntoConstraints = false

        searchContent.translatesAutoresizingMaskIntoConstraints = false
        searchContent.addSubview(searchIcon)
        searchContent.addSubview(search)
        searchContent.addSubview(clearButton)
        glass.effectIsInteractive = true
        glass.contentView = searchContent
        NSLayoutConstraint.activate([
            searchLeading,
            searchIcon.centerYAnchor.constraint(equalTo: searchContent.centerYAnchor),
            searchIconWidth,
            searchIconGap,
            search.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -8),
            searchCenter,
            searchTrailing,
            clearButton.centerYAnchor.constraint(equalTo: searchContent.centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: 26),
            clearButton.heightAnchor.constraint(equalToConstant: 28),
            headerHeight
        ])

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("App"))
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.intercellSpacing = .zero
        table.style = .plain
        table.backgroundColor = .clear
        table.setAccessibilityLabel("Applications")
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)

        scroll.documentView = table
        scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        emptyMessage.translatesAutoresizingMaskIntoConstraints = false
        emptyMessage.font = .systemFont(ofSize: 13, weight: .medium)
        emptyMessage.textColor = .secondaryLabelColor
        resultArea.addSubview(scroll)
        resultArea.addSubview(emptyMessage)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: resultArea.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: resultArea.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: resultArea.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: resultArea.bottomAnchor),
            emptyMessage.centerXAnchor.constraint(equalTo: resultArea.centerXAnchor),
            emptyMessage.centerYAnchor.constraint(equalTo: resultArea.centerYAnchor)
        ])

        feedback.font = .systemFont(ofSize: 11, weight: .medium)
        feedback.textColor = .secondaryLabelColor
        feedback.lineBreakMode = .byTruncatingTail
        openButton.isBordered = false
        openButton.controlSize = .small
        openButton.target = self
        openButton.action = #selector(openSelection)
        panel.defaultButtonCell = openButton.cell as? NSButtonCell
        feedback.translatesAutoresizingMaskIntoConstraints = false
        openButton.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(feedback)
        footer.addSubview(openButton)
        NSLayoutConstraint.activate([
            footerHeight,
            feedback.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 3),
            feedback.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            feedback.trailingAnchor.constraint(lessThanOrEqualTo: openButton.leadingAnchor, constant: -16),
            openButton.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -2),
            openButton.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])

        let stack = panelStack
        for view in [glass, resultArea, footer] { stack.addArrangedSubview(view) }
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        surface.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(surface)
        surface.addSubview(stack)
        panelInsets = [
            stack.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        ]
        NSLayoutConstraint.activate(panelInsets + [
            surface.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            surface.topAnchor.constraint(equalTo: backdrop.topAnchor),
            surface.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
            topInset,
            bottomInset,
            glass.widthAnchor.constraint(equalTo: stack.widthAnchor),
            resultArea.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        icons.countLimit = 96
        applyAppearance()
    }

    private func setAppearance(_ selection: LauncherAppearance) {
        guard selection != appearance else { return }
        appearance = selection
        selection.save(to: .standard)
        applyAppearance()
        if panel.isVisible { updateResults() }
    }

    private func applyAppearance() {
        let layout = appearance.layout
        let theme = appearance.theme
        let colors = theme.colors
        panel.appearance = theme.appearance
        surface.color = colors.base
        glass.tintColor = colors.glass
        let compact = layout == .compact
        let cornerRadius: CGFloat = compact ? 11 : 18
        panel.contentView?.layer?.cornerRadius = cornerRadius
        glass.cornerRadius = cornerRadius
        headerHeight.constant = layout.searchHeight
        searchLeading.constant = compact ? 9 : 16
        searchTrailing.constant = compact ? 4 : 12
        searchIconGap.constant = compact ? 6 : 12
        searchIconWidth.constant = compact ? 18 : 22
        searchIcon.symbolConfiguration = .init(pointSize: compact ? 14 : 18, weight: .medium)
        // Nudge the compact field down to align its text optically with the search icon.
        searchCenter.constant = compact ? -1 : 0
        for inset in panelInsets { inset.constant = compact ? 12 : 16 }
        search.font = .systemFont(ofSize: compact ? 16 : 22, weight: .medium)
        search.textColor = colors.text
        searchIcon.contentTintColor = colors.secondary
        clearButton.contentTintColor = colors.secondary
        emptyMessage.textColor = colors.secondary
        feedback.textColor = colors.secondary
        footerHeight.constant = layout.footerHeight
        bottomInset.constant = layout.bottomInset
        topInset.constant = layout.topInset
        panelStack.setCustomSpacing(layout.footerGap, after: resultArea)
        openButton.font = .systemFont(ofSize: compact ? 12 : 13, weight: .semibold)
        openButton.contentTintColor = colors.accent
        table.rowHeight = layout.rowHeight
    }

    @objc private func toggleFromMenu() { toggle(receivedAt: GetCurrentEventTime()) }

    private func toggle(receivedAt: EventTime, clipboardMode: Bool = false) {
        if panel.isVisible {
            if showingClipboard == clipboardMode { dismiss() }
            else { setClipboardMode(clipboardMode) }
            return
        }
        setClipboardMode(clipboardMode)
        panel.lastDragOrigin = nil
        updateResults()
        let screens = NSScreen.screens
        let savedPosition = UserDefaults.standard.array(forKey: positionKey) as? [Double]
        if let savedPosition, savedPosition.count == 2, savedPosition.allSatisfy(\.isFinite),
           let screen = screens.first(where: {
               $0.frame.contains(NSPoint(x: savedPosition[0] + 1, y: savedPosition[1] - 1))
           }) {
            let topLeft = NSPoint(x: savedPosition[0], y: savedPosition[1])
            panel.setFrameOrigin(LauncherPanel.restoredOrigin(topLeft: topLeft, size: panel.frame.size,
                                                             in: screen.visibleFrame))
        } else if let screen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2,
                                          y: max(area.minY, area.midY + 120 - panel.frame.height)))
        }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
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

    private func openClipboard() {
        guard clipboard.isEnabled else { showSettings(); return }
        clipboard.capture()
        toggle(receivedAt: GetCurrentEventTime(), clipboardMode: true)
    }

    private func setClipboardMode(_ enabled: Bool) {
        showingClipboard = enabled
        let prompt = enabled ? "Search clipboard history" : "Search apps"
        search.placeholderString = prompt
        search.setAccessibilityLabel(prompt)
        search.stringValue = ""
        if panel.isVisible {
            updateResults()
            panel.makeFirstResponder(search)
        }
    }

    private func handleClipboardKey(_ event: NSEvent) -> Bool {
        guard showingClipboard else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.keyCode == kVK_Escape, modifiers.isEmpty {
            setClipboardMode(false)
            return true
        }
        guard event.keyCode == kVK_Delete, modifiers == .command else { return false }
        if !event.isARepeat, results.indices.contains(table.selectedRow),
           case let .clipboardEntry(text) = results[table.selectedRow] {
            let row = table.selectedRow
            clipboard.remove(text)
            if !results.isEmpty {
                let next = min(row, results.count - 1)
                table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
                table.scrollRowToVisible(next)
            }
        }
        return true
    }

    func windowDidMove(_ notification: Notification) {
        let frame = panel.frame
        guard let lastOrigin = panel.lastDragOrigin, lastOrigin != frame.origin else { return }
        panel.lastDragOrigin = frame.origin
        UserDefaults.standard.set([Double(frame.minX), Double(frame.maxY)], forKey: positionKey)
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

    @objc private func clearSearch() {
        search.stringValue = ""
        panel.makeFirstResponder(search)
        updateResults()
    }

    private func updateResults() {
        clearButton.isHidden = search.stringValue.isEmpty
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = showingClipboard && results.indices.contains(table.selectedRow) ? results[table.selectedRow] : nil
        if showingClipboard {
            results = clipboard.entries.filter { query.isEmpty || $0.localizedStandardContains(query) }
                .map(LauncherResult.clipboardEntry)
        } else {
            results = LauncherResult.search(query, applications: applications, history: history)
        }
        table.reloadData()
        emptyMessage.stringValue = query.isEmpty ? "No apps found" : "No matching apps"
        if showingClipboard { emptyMessage.stringValue = query.isEmpty ? "Clipboard history is empty" : "No matching clips" }
        emptyMessage.isHidden = !results.isEmpty
        scroll.isHidden = results.isEmpty
        feedback.stringValue = showingClipboard ? "⌘⌫  Delete    Esc  Back" : "↑↓  Navigate    Esc  Close"
        var frame = panel.frame
        let layout = appearance.layout
        let height = layout.height(resultCount: results.count)
        if frame.height != height || frame.width != layout.width {
            frame.origin.y += frame.height - height
            frame.size = NSSize(width: layout.width, height: height)
            if let screen = panel.screen { frame.origin.y = max(screen.visibleFrame.minY, frame.origin.y) }
            panel.lastDragOrigin = nil
            panel.setFrame(frame, display: panel.isVisible)
            if panel.isVisible { panel.invalidateShadow() }
        }
        if !results.isEmpty {
            var row = 0
            if case let .clipboardEntry(text)? = selected {
                row = results.firstIndex {
                    if case let .clipboardEntry(entry) = $0 { return entry == text }
                    return false
                } ?? 0
            }
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
        updateSelectionAction()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateSelectionAction()
    }

    private func updateSelectionAction() {
        let row = table.selectedRow
        let hasSelection = results.indices.contains(row)
        var action = showingClipboard ? "Copy" : "Open"
        if hasSelection, case let .application(app) = results[row], runningApplication(for: app) != nil {
            action = "Switch"
        }
        openButton.isEnabled = hasSelection
        openButton.title = "\(action)  ↵"
        openButton.setAccessibilityLabel(action)
    }

    private func runningApplication(for app: Application) -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.standardizedFileURL == app.url
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = LauncherResultRow()
        view.accent = appearance.theme.colors.accent
        return view
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let result = results[row]
        let cell = tableView.makeView(withIdentifier: LauncherResultCell.reuseIdentifier, owner: self)
            as? LauncherResultCell ?? LauncherResultCell(frame: .zero)
        switch result {
        case let .application(app):
            let key = app.url as NSURL
            let icon = icons.object(forKey: key) ?? NSWorkspace.shared.icon(forFile: app.url.path)
            icons.setObject(icon, forKey: key)
            cell.display(name: result.name, location: app.location, icon: icon, tooltip: app.url.path,
                         appearance: appearance)
        case .settings:
            let icon = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
            cell.display(name: result.name, location: "Global shortcut", icon: icon, tooltip: nil,
                         appearance: appearance)
        case .clipboardHistory, .clipboardEntry:
            let icon = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)
            cell.display(name: result.name, location: showingClipboard ? "Text" : "Command", icon: icon,
                         tooltip: nil, appearance: appearance)
        }
        return cell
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
        let selected: Application
        switch results[table.selectedRow] {
        case let .application(app): selected = app
        case .settings: showSettings(); return
        case .clipboardHistory: openClipboard(); return
        case let .clipboardEntry(text):
            if clipboard.copy(text) { dismiss() }
            else { feedback.stringValue = "Couldn’t copy this entry" }
            return
        }
        let query = search.stringValue
        dismiss()
        if let running = runningApplication(for: selected), running.activate(options: []) {
            recordPick(selected, query: query)
            return
        }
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
                } else {
                    self.recordPick(selected, query: query)
                }
            }
        }
    }

    private func recordPick(_ app: Application, query: String) {
        history.record(app, for: query)
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }
}

if CommandLine.arguments.contains("--clipboard-self-check") {
    let suite = "psst.clipboard.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    let board = NSPasteboard.withUniqueName()
    defer {
        board.releaseGlobally()
        defaults.removePersistentDomain(forName: suite)
    }
    let history = ClipboardHistory(defaults: defaults, pasteboard: { board })
    func write(_ text: String, concealed: Bool = false) {
        let item = NSPasteboardItem()
        precondition(item.setString(text, forType: .string))
        if concealed {
            precondition(item.setString("", forType: .init(rawValue: "org.nspasteboard.ConcealedType")))
        }
        board.clearContents()
        precondition(board.writeObjects([item]))
        history.capture()
    }
    write("Before opt-in")
    precondition(history.entries.isEmpty)
    history.setEnabled(true)
    defer { history.stop() }
    write("First")
    write("Second")
    write("First")
    write("Secret", concealed: true)
    precondition(history.entries == ["First", "Second"])
    precondition(history.copy("Second"))
    history.capture()
    precondition(board.string(forType: .string) == "Second" && history.entries == ["First", "Second"])
    history.remove("First")
    precondition(ClipboardHistory(defaults: defaults).entries == ["Second"])
    for index in 1...51 { write("Clip \(index)") }
    precondition(history.entries.count == 50 && history.entries.first == "Clip 51")
    history.clear()
    precondition(ClipboardHistory(defaults: defaults).entries.isEmpty)
    history.setEnabled(false)
    write("After opt-out")
    precondition(history.entries.isEmpty)
    print("Clipboard opt-in, capture, privacy markers, copy, persistence, and removal checks passed")
} else if CommandLine.arguments.contains("--self-check") {
    let app = Application(name: "Café Notes", url: URL(fileURLWithPath: "/Café Notes.app"))
    let result = LauncherResult.application(app)
    precondition(result.rank(for: "CAFE NOTES") == 0)
    precondition(result.rank(for: "cafe") == 1)
    precondition(result.rank(for: "notes") == 2)
    precondition(result.rank(for: "cn") == 3)
    precondition(result.rank(for: "ote") == 4)
    precondition(result.rank(for: "cns") == 5)
    precondition(result.rank(for: "mail") == nil)
    let systemSettings = Application(name: "System Settings", url: URL(fileURLWithPath: "/System Settings.app"))
    let vscode = Application(name: "Visual Studio Code", url: URL(fileURLWithPath: "/Visual Studio Code.app"))
    let swiftTerm = Application(name: "SwiftTerm", url: URL(fileURLWithPath: "/SwiftTerm.app"))
    let onePassword = Application(name: "1Password", url: URL(fileURLWithPath: "/1Password.app"))
    let terminal = Application(name: "Terminal", url: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
    precondition(LauncherResult.search("sett", applications: [systemSettings]).map(\.name)
                 == ["System Settings", "Psst Settings"])
    precondition(LauncherResult.search("ss", applications: [systemSettings]).map(\.name)
                 == ["System Settings", "Psst Settings"])
    precondition(LauncherResult.search("sysset", applications: [systemSettings]).map(\.name) == ["System Settings"])
    precondition(LauncherResult.search("vsc", applications: [vscode, systemSettings]).map(\.name)
                 == ["Visual Studio Code"])
    precondition(LauncherResult.search("vs c", applications: [vscode, systemSettings]).map(\.name)
                 == ["Visual Studio Code"])
    precondition(LauncherResult.application(swiftTerm).rank(for: "st") == 3)
    precondition(LauncherResult.application(onePassword).rank(for: "pass") == 2)
    precondition(LauncherResult.search("trml", applications: [terminal, vscode]).map(\.name) == ["Terminal"])
    precondition(LauncherResult.search("", applications: [systemSettings]).map(\.name) == ["System Settings"])
    precondition(LauncherResult.search("clip", applications: []).map(\.name) == ["Clipboard History"])
    let calculator = Application(name: "Calculator", url: URL(fileURLWithPath: "/Calculator.app"))
    let calendar = Application(name: "Calendar", url: URL(fileURLWithPath: "/Calendar.app"))
    let apps = [calculator, calendar, systemSettings]
    var history = LauncherHistory()
    history.record(calendar, for: " CÁL ")
    history.record(calendar, for: "cal")
    history.record(calculator, for: "cal")
    let savedHistory = try JSONEncoder().encode(history)
    let learnedHistory = try JSONDecoder().decode(LauncherHistory.self, from: savedHistory)
    precondition(LauncherResult.search("cal", applications: apps, history: learnedHistory).map(\.name)
                 == ["Calendar", "Calculator"])
    precondition(LauncherResult.search("calc", applications: apps, history: learnedHistory).map(\.name)
                 == ["Calculator"])
    history.record(calendar, for: "")
    precondition(LauncherResult.search("", applications: apps, history: history).map(\.name)
                 == ["Calendar", "Calculator", "System Settings"])
    precondition(LauncherResult.search("", applications: [systemSettings, calendar], history: learnedHistory).map(\.name)
                 == ["Calendar", "System Settings"])
    let utility = Application(name: "Terminal", url: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
    precondition(utility.location == "macOS · Utilities")
    precondition(LauncherShortcut.standard.displayName == "⌃⌥Space")
    let shortcutData = try JSONEncoder().encode(LauncherShortcut.standard)
    let restored = try JSONDecoder().decode(LauncherShortcut.self, from: shortcutData)
    precondition(restored == .standard)
    precondition(LauncherLayout.expanded.height(resultCount: 6) == 406)
    precondition(LauncherLayout.compact.height(resultCount: 6) == 281)
    precondition(LauncherLayout.compact.height(resultCount: 0) == 121)
    precondition(LauncherTheme.allCases.map(\.title) == ["System", "Latte", "Frappé", "Macchiato", "Mocha"])
    precondition(MidnightPeek.eyeOffset(toward: .zero) == .zero)
    precondition(MidnightPeek.eyeOffset(toward: NSPoint(x: -100, y: 0)) == NSPoint(x: -23, y: 0))
    let distantCat = MidnightPeek.pose(at: 1.2)
    let duckingCat = MidnightPeek.pose(at: 0.7)
    let reachingCat = MidnightPeek.pose(at: 0.1)
    precondition(distantCat.duck == 0 && distantCat.reach == 0)
    precondition(duckingCat.duck > 0 && duckingCat.reach == 0)
    precondition(reachingCat.duck == 1 && reachingCat.reach == 1)
    let display = NSRect(x: -1_000, y: 50, width: 1_000, height: 800)
    let savedCorner = NSPoint(x: -700, y: 720)
    for layout in LauncherLayout.allCases {
        let height = layout.height(resultCount: layout == .compact ? 0 : 6)
        let size = NSSize(width: 490, height: height)
        let origin = LauncherPanel.restoredOrigin(topLeft: savedCorner, size: size, in: display)
        precondition(origin.x == savedCorner.x && origin.y + height == savedCorner.y)
    }
    precondition(LauncherPanel.restoredOrigin(topLeft: NSPoint(x: -100, y: 200),
                                             size: NSSize(width: 490, height: 406), in: display)
                 == NSPoint(x: -490, y: 50))
    print("Search, history, shortcut, appearance, and window position checks passed")
} else {
    let launcher = Launcher()
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.delegate = launcher
    NSApplication.shared.run()
}

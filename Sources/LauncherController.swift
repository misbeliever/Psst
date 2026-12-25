import AppKit
import Carbon.HIToolbox

final class Launcher: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSTableViewDataSource,
                      NSTableViewDelegate, NSWindowDelegate {
    let panel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 420),
                                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let surface = LauncherSurface()
    let searchHeader = NSView()
    let searchIcon = NSImageView()
    let search = NSTextField()
    let clearButton = NSButton()
    let clipboardPill = ActionPillButton(title: LauncherShortcut.clipboard.displayName,
                                                 symbolName: "clipboard", fontSize: 11.5)
    let trailingSearchStack = NSStackView()
    let peekBadge = MidnightPeekMark()
    let headerDivider = HairlineView()
    let sectionHeader = NSView()
    let sectionLabel = NSTextField(labelWithString: "APPLICATIONS")
    let resultArea = NSView()
    let scroll = NSScrollView()
    let table = NSTableView()
    let selectionPill = SelectionPillView()
    var suppressNextSelectionSlide = true
    let emptyMessage = NSTextField(labelWithString: "")
    let footerDivider = HairlineView()
    let footer = FooterWashView()
    let hintStack = NSStackView()
    let navigateKey = KeycapView("↑↓")
    let navigateLabel = NSTextField(labelWithString: "Navigate")
    let closeKey = KeycapView("Esc")
    let closeLabel = NSTextField(labelWithString: "Close")
    let statusMessage = NSTextField(labelWithString: "")
    let openTrigger = FooterActionButton()

    lazy var headerHeight = searchHeader.heightAnchor.constraint(equalToConstant: appearance.layout.searchHeight)
    lazy var sectionHeight = sectionHeader.heightAnchor.constraint(equalToConstant: appearance.layout.sectionHeight)
    lazy var footerHeight = footer.heightAnchor.constraint(equalToConstant: appearance.layout.footerHeight)
    lazy var searchLeading = searchIcon.leadingAnchor.constraint(equalTo: searchHeader.leadingAnchor, constant: 18)
    lazy var searchTrailing = searchHeader.trailingAnchor.constraint(equalTo: trailingSearchStack.trailingAnchor, constant: 16)
    lazy var searchIconWidth = searchIcon.widthAnchor.constraint(equalToConstant: 20)
    lazy var peekWidth = peekBadge.widthAnchor.constraint(equalToConstant: 24)
    lazy var peekHeight = peekBadge.heightAnchor.constraint(equalToConstant: 24)
    lazy var scrollLeading = scroll.leadingAnchor.constraint(equalTo: resultArea.leadingAnchor, constant: 10)
    lazy var scrollTrailing = resultArea.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: 10)
    lazy var scrollTop = scroll.topAnchor.constraint(equalTo: resultArea.topAnchor, constant: 4)
    lazy var scrollBottom = resultArea.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8)
    lazy var sectionLeading = sectionLabel.leadingAnchor.constraint(equalTo: sectionHeader.leadingAnchor, constant: 18)
    lazy var footerLeading = hintStack.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 16)
    lazy var footerTrailing = footer.trailingAnchor.constraint(equalTo: openTrigger.trailingAnchor, constant: 16)

    var appearance = LauncherAppearance(defaults: .psst)
    let icons = NSCache<NSURL, NSImage>()
    private let iconQueue = DispatchQueue(label: "local.psst.icons", qos: .userInitiated)
    private var pendingIconURLs: Set<URL> = []
    private lazy var clipboardCommandIcon = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)
    private lazy var clipboardEntryIcon = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
    private var folderMonitors: [DispatchSourceFileSystemObject] = []
    private var folderRefreshWork: DispatchWorkItem?
    var paneIcons: [String: NSImage] = [:]
    lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var applications: [Application] = []
    var results: [LauncherResult] = []
    var renderedQuery: String?
    var renderedClipboardMode = false
    var needsTableReload = true
    var resultsWarmForEmptyAppMode = false
    let runningApps = RunningAppsMonitor()
    private var upgradeMonitor: DispatchSourceFileSystemObject?
    let hotKeys = GlobalHotKeyManager()
    var lastApplicationRefresh: TimeInterval = 0
    static let applicationRefreshInterval: TimeInterval = 30
    var shortcut = UserDefaults.psst.data(forKey: "launcherShortcut")
        .flatMap { try? JSONDecoder().decode(LauncherShortcut.self, from: $0) }
        .flatMap { $0.isValid && !$0.isReservedSystemCommand ? $0 : nil } ?? .standard
    lazy var onShortcutUnavailable: () -> Void = { [weak self] in self?.showSettings() }
    lazy var signInDate = LoginItem.signInDate()
    private var ignoredSignInOpen = false
    // Tests replace these so they never open or quit a real app.
    var launchApplication: (URL, NSWorkspace.OpenConfiguration, @escaping (Error?) -> Void) -> Void = { url, config, done in
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in done(error) }
    }
    var terminateApplication: (NSRunningApplication) -> Bool = { $0.terminate() }
    let clipboard = ClipboardHistory()
    var showingClipboard = false
    var openedDirectlyInClipboard = false
    var settingsLoaded = false
    var previewingFromSettings = false
    var settingsIconCache: (theme: LauncherTheme, isLight: Bool, image: NSImage)?
    lazy var settings: ShortcutSettings = {
        let controller = ShortcutSettings(
            update: { [weak self] in self?.setShortcut($0) ?? false },
            updateAppearance: { [weak self] in self?.setAppearance($0) },
            clipboard: clipboard,
            updateClipboard: { [weak self] in self?.handleClipboardPreferenceChange() ?? false }
        )
        controller.onClose = { [weak self] in self?.endSettingsPreview() }
        return controller
    }()
    var refreshing = false
    private var pendingForcedRefresh = false
    private var lastAnnouncement: String?
    var pendingLaunchID: UUID?
    let measure = CommandLine.arguments.contains("--measure")
    let positionKey = "launcherTopLeft"
    static let historyKey = "launcherHistory"
    var history = UserDefaults.psst.data(forKey: Launcher.historyKey)
        .flatMap { try? JSONDecoder().decode(LauncherHistory.self, from: $0) } ?? LauncherHistory()

    func applicationDidFinishLaunching(_ notification: Notification) {
        configurePanel()
        clipboard.didChange = { [weak self] in
            guard let self else { return }
            if self.panel.isVisible, self.showingClipboard {
                self.updateResults()
            }
            if self.settingsLoaded {
                self.settings.refreshClipboardState(shortcutRegistered: self.hotKeys.isClipboardRegistered)
            }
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
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Psst", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu

        if let button = statusItem.button {
            button.image = MidnightPeek.menuBarImage()
        }
        let menu = NSMenu()
        let openItem = NSMenuItem(title: "Open Psst", action: #selector(toggleFromMenu), keyEquivalent: "")
        openItem.target = self
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(openItem)
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Psst", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        hotKeys.onMainPressed = { [weak self] receivedAt in self?.toggle(receivedAt: receivedAt) }
        hotKeys.onClipboardPressed = { [weak self] in self?.openClipboard() }
        registerHotKeys()
        watchHomebrewUpgrades()
        LoginItem.current.replaceOld()

        runningApps.onLaunch = { [weak self] url, app in
            guard let self else { return }
            if self.applications.contains(where: { $0.resolvedURL == url }) {
                self.runningAppsChanged()
            } else if app.activationPolicy == .regular {
                self.refreshApplications(force: true)
            }
        }
        runningApps.onTerminate = { [weak self] url in
            guard let self, self.applications.contains(where: { $0.resolvedURL == url }) else { return }
            self.runningAppsChanged()
        }
        runningApps.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(displayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(displayOptionsChanged), name: NSColor.systemColorsDidChangeNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(displayOptionsChanged),
            name: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
        startFolderWatchers()
        refreshApplications(force: true)
    }

    private func startFolderWatchers() {
        guard folderMonitors.isEmpty else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = ["/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
                     home.appendingPathComponent("Applications").path]
        for path in paths {
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
            source.setEventHandler { [weak self] in
                guard let self else { return }
                self.folderRefreshWork?.cancel()
                let work = DispatchWorkItem { [weak self] in self?.refreshApplications(force: true) }
                self.folderRefreshWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
            }
            source.setCancelHandler { close(fd) }
            source.resume()
            folderMonitors.append(source)
        }
    }

    func registerHotKeys() {
        if hotKeys.install() { _ = hotKeys.registerMain(shortcut) }
        _ = registerClipboardShortcut()
        // Without its shortcut Psst looks dead. Settings shows the problem and lets the user pick another.
        if !hotKeys.isMainRegistered { onShortcutUnavailable() }
    }

    private func watchHomebrewUpgrades() {
        upgradeMonitor = HomebrewInstallation(app: Bundle.main.bundleURL)?.watchUpgrades { [weak self] app in
            guard let self, let bundle = Bundle(url: app),
                  bundle.bundleIdentifier == Bundle.main.bundleIdentifier else { return }
            self.upgradeMonitor?.cancel()
            self.hotKeys.unregisterAll()
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: app, configuration: config) { running, error in
                DispatchQueue.main.async {
                    if running != nil {
                        NSApp.terminate(nil)
                    } else {
                        self.registerHotKeys()
                        self.watchHomebrewUpgrades()
                        if let error { NSApp.presentError(error) }
                    }
                }
            }
        }
    }

    func runningAppsChanged() {
        if !panel.isVisible {
            // The hidden panel keeps its rows for a fast open, so rebuild them now.
            needsTableReload = true
            scheduleOffscreenPrepare()
        } else if !showingClipboard {
            refreshRunningIndicators()
        }
    }

    private func refreshRunningIndicators() {
        let visibleRows = table.rows(in: table.visibleRect)
        if visibleRows.length > 0 {
            table.reloadData(forRowIndexes: IndexSet(integersIn: visibleRows.location..<(visibleRows.location + visibleRows.length)),
                             columnIndexes: IndexSet(integer: 0))
        }
        updateSelectionAction()
    }

    private func handleClipboardPreferenceChange() -> Bool {
        let registered = registerClipboardShortcut()
        if !clipboard.isEnabled, showingClipboard {
            setClipboardMode(false)
        }
        updateClipboardChromeVisibility()
        return registered
    }

    private func registerClipboardShortcut() -> Bool {
        guard clipboard.isEnabled, !shortcut.conflicts(with: .clipboard) else {
            hotKeys.unregisterClipboard()
            return false
        }
        return hotKeys.registerClipboard(.clipboard)
    }

    private func setShortcut(_ candidate: LauncherShortcut) -> Bool {
        guard candidate.isValid, !candidate.isReservedSystemCommand else { return false }
        if clipboard.isEnabled, candidate.conflicts(with: .clipboard) { return false }
        if hotKeys.isMainRegistered, candidate.conflicts(with: shortcut) { return true }
        guard let data = try? JSONEncoder().encode(candidate),
              hotKeys.install(),
              hotKeys.registerMain(candidate) else { return false }
        shortcut = candidate
        UserDefaults.psst.set(data, forKey: "launcherShortcut")
        return true
    }

    @objc func showSettings() {
        pendingLaunchID = nil
        dismiss()
        // Let the nonactivating launcher release keyboard focus before raising Settings.
        DispatchQueue.main.async {
            self.settingsLoaded = true
            self.settings.show(shortcut: self.shortcut, isRegistered: self.hotKeys.isMainRegistered,
                               appearance: self.appearance, clipboardShortcutRegistered: self.hotKeys.isClipboardRegistered)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if isRepeatedSignInOpen() { return false }
        if !panel.isVisible { toggleFromMenu() }
        return false
    }

    /// If macOS keeps the login item of an earlier version, Psst is opened twice at sign-in.
    /// The second request must not show the panel. Only one is ignored, so opening Psst by hand still works.
    func isRepeatedSignInOpen(now: Date = Date()) -> Bool {
        guard !ignoredSignInOpen, let signInDate, (0..<60).contains(now.timeIntervalSince(signInDate)) else { return false }
        ignoredSignInOpen = true
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        upgradeMonitor?.cancel()
        folderRefreshWork?.cancel()
        for monitor in folderMonitors { monitor.cancel() }
        folderMonitors.removeAll()
        runningApps.stop()
        hotKeys.unregisterAll()
        clipboard.stop()
    }

    @objc private func toggleFromMenu() { toggle(receivedAt: GetCurrentEventTime()) }

    @objc func toggleClipboardFromPill() {
        guard clipboard.isEnabled else { showSettings(); return }
        if showingClipboard {
            setClipboardMode(false)
        } else {
            clipboard.capture()
            setClipboardMode(true)
        }
    }

    private func toggle(receivedAt: EventTime, clipboardMode: Bool = false) {
        if panel.isVisible, !previewingFromSettings {
            if showingClipboard == clipboardMode { dismiss() }
            else { setClipboardMode(clipboardMode) }
            return
        }
        let t0 = measure ? GetCurrentEventTime() : 0
        prepareForPresentation(clipboardMode: clipboardMode)
        let tResults = measure ? GetCurrentEventTime() : 0
        let screens = NSScreen.screens
        let savedPosition = UserDefaults.psst.array(forKey: positionKey) as? [Double]
        var targetOrigin: NSPoint?
        if let savedPosition, savedPosition.count == 2, savedPosition.allSatisfy(\.isFinite),
           let screen = screens.first(where: {
               $0.frame.contains(NSPoint(x: savedPosition[0] + 1, y: savedPosition[1] - 1))
           }) {
            let topLeft = NSPoint(x: savedPosition[0], y: savedPosition[1])
            targetOrigin = LauncherPanel.restoredOrigin(topLeft: topLeft, size: panel.frame.size,
                                                        in: screen.visibleFrame)
        } else if let screen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            targetOrigin = NSPoint(x: area.midX - panel.frame.width / 2,
                                   y: max(area.minY, area.midY + 120 - panel.frame.height))
        }
        if let targetOrigin, panel.frame.origin != targetOrigin {
            panel.setFrameOrigin(targetOrigin)
        }
        let tPos = measure ? GetCurrentEventTime() : 0
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel.alphaValue = 1
        if search.currentEditor() == nil || search.currentEditor() !== panel.firstResponder {
            panel.makeFirstResponder(search)
            applyFieldEditorCaretColor()
        }
        let tFocus = measure ? GetCurrentEventTime() : 0
        panel.makeKeyAndOrderFront(nil)
        let tOrder = measure ? GetCurrentEventTime() : 0
        panel.displayIfNeeded()
        let tDisplay = measure ? GetCurrentEventTime() : 0
        if measure {
            print(String(
                format: "panel_ready_ms=%.2f dispatch_ms=%.2f results_ms=%.2f position_ms=%.2f order_ms=%.2f focus_ms=%.2f display_ms=%.2f key=%@ focused=%@",
                (tDisplay - receivedAt) * 1_000,
                (t0 - receivedAt) * 1_000,
                (tResults - t0) * 1_000,
                (tPos - tResults) * 1_000,
                (tOrder - tFocus) * 1_000,
                (tFocus - tPos) * 1_000,
                (tDisplay - tOrder) * 1_000,
                panel.isKeyWindow ? "yes" : "no",
                search.currentEditor() != nil && search.currentEditor() === panel.firstResponder ? "yes" : "no"
            ))
            fflush(stdout)
        }
        refreshApplications()
    }

    func prepareForPresentation(clipboardMode: Bool) {
        // A previous launch may still finish, but its error belongs to the old search.
        pendingLaunchID = nil
        previewingFromSettings = false
        openedDirectlyInClipboard = clipboardMode
        panel.lastDragOrigin = nil
        resetFooterHints()
        if !clipboardMode, resultsWarmForEmptyAppMode, !showingClipboard, search.stringValue.isEmpty, !needsTableReload {
            if !results.isEmpty, table.selectedRow != 0 {
                suppressNextSelectionSlide = true
                table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                table.scrollRowToVisible(0)
                syncSelectionPill(animated: false)
                updateSelectionAction()
            }
        } else {
            setClipboardMode(clipboardMode)
            updateResults()
        }
    }

    private func openClipboard() {
        guard clipboard.isEnabled else { showSettings(); return }
        clipboard.capture()
        toggle(receivedAt: GetCurrentEventTime(), clipboardMode: true)
    }

    func setClipboardMode(_ enabled: Bool) {
        showingClipboard = enabled
        table.setAccessibilityLabel(enabled ? "Clipboard History" : "Applications")
        updateSearchPlaceholder()
        search.stringValue = ""
        updateClipboardChromeVisibility()
        if panel.isVisible {
            updateResults()
            panel.makeFirstResponder(search)
            applyFieldEditorCaretColor()
        }
    }

    private static let quickLaunchKeyCodes: [UInt16] = [
        UInt16(kVK_ANSI_1), UInt16(kVK_ANSI_2), UInt16(kVK_ANSI_3),
        UInt16(kVK_ANSI_4), UInt16(kVK_ANSI_5), UInt16(kVK_ANSI_6)
    ]

    func handlePanelKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers.isEmpty, event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
            if (search.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
            // Holding Return must not open the next result after the list changes.
            if !event.isARepeat { openSelection() }
            return true
        }
        if modifiers == .command {
            if event.keyCode == UInt16(kVK_ANSI_Q) {
                if !event.isARepeat, results.indices.contains(table.selectedRow),
                   case let .application(app) = results[table.selectedRow],
                   let running = runningApplication(for: app) {
                    _ = terminateApplication(running)
                }
                return true
            }
            if !event.isARepeat {
                if event.keyCode == UInt16(kVK_ANSI_Comma) {
                    showSettings()
                    return true
                }
                if let index = Self.quickLaunchKeyCodes.firstIndex(of: event.keyCode) {
                    let firstVisible = max(0, table.rows(in: table.visibleRect).location)
                    let target = firstVisible + index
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
        if event.keyCode == kVK_Escape, modifiers.isEmpty {
            if (search.currentEditor() as? NSTextView)?.hasMarkedText() == true { return false }
            if openedDirectlyInClipboard { dismiss() } else { setClipboardMode(false) }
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
        UserDefaults.psst.set([Double(frame.minX), Double(frame.maxY)], forKey: positionKey)
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !previewingFromSettings else { return }
        panel.orderOut(nil)
        scheduleOffscreenPrepare()
    }

    func dismiss() {
        previewingFromSettings = false
        openedDirectlyInClipboard = false
        lastAnnouncement = nil
        panel.orderOut(nil)
        scheduleOffscreenPrepare()
    }

    func scheduleOffscreenPrepare() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.panel.isVisible else { return }
            if !self.resultsWarmForEmptyAppMode || self.showingClipboard || !self.search.stringValue.isEmpty || self.needsTableReload {
                self.setClipboardMode(false)
                self.updateResults()
            }
            if self.search.currentEditor() == nil || self.search.currentEditor() !== self.panel.firstResponder {
                self.panel.makeFirstResponder(self.search)
                self.applyFieldEditorCaretColor()
            }
        }
    }

    func refreshApplications(force: Bool = false) {
        guard !refreshing else {
            if force { pendingForcedRefresh = true }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastApplicationRefresh >= Self.applicationRefreshInterval else { return }
        lastApplicationRefresh = now
        refreshing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let applications = Application.installed()
            DispatchQueue.main.async {
                self.refreshing = false
                self.applyApplicationRefresh(applications)
                if self.pendingForcedRefresh {
                    self.pendingForcedRefresh = false
                    self.refreshApplications(force: true)
                }
            }
        }
    }

    func applyApplicationRefresh(_ applications: [Application]) {
        guard applications != self.applications else { return }
        self.applications = applications
        resultsWarmForEmptyAppMode = false
        updateResults(preservingSelection: true)
    }

    func controlTextDidBeginEditing(_ obj: Notification) { applyFieldEditorCaretColor() }
    func controlTextDidChange(_ notification: Notification) { updateResults() }

    @objc func clearSearch() {
        search.stringValue = ""
        panel.makeFirstResponder(search)
        applyFieldEditorCaretColor()
        updateResults()
    }

    private func announce(_ message: String) {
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

    private func announceCurrentSelection() {
        guard results.indices.contains(table.selectedRow) else { return }
        let result = results[table.selectedRow]
        let isRunning: Bool
        if case let .application(app) = result {
            isRunning = runningApplication(for: app) != nil
        } else {
            isRunning = false
        }
        let runningSuffix = isRunning ? ", Running" : ""
        announce("\(result.name)\(runningSuffix), \(actionTitle(for: result))")
    }

    private func showTransientError(_ message: String) {
        statusMessage.stringValue = message
        statusMessage.isHidden = false
        for view in hintStack.arrangedSubviews where view !== statusMessage {
            view.isHidden = true
        }
        announce(message)
    }

    private func resetFooterHints() {
        statusMessage.isHidden = true
        for view in hintStack.arrangedSubviews where view !== statusMessage {
            view.isHidden = false
        }
        if showingClipboard {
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
        updateClipboardChromeVisibility()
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
            nextResults = LauncherResult.search(query, applications: applications, history: history)
        }
        let dataChanged = needsTableReload || nextResults != results || query != renderedQuery
            || showingClipboard != renderedClipboardMode
        if dataChanged {
            results = nextResults
            renderedQuery = query
            renderedClipboardMode = showingClipboard
            needsTableReload = false
            table.reloadData()
        }
        resultsWarmForEmptyAppMode = !showingClipboard && query.isEmpty && !needsTableReload
        updateSectionHeaderText()
        emptyMessage.stringValue = query.isEmpty ? "No apps found" : "No matching apps"
        if showingClipboard { emptyMessage.stringValue = query.isEmpty ? "Clipboard history is empty" : "No matching clips" }
        emptyMessage.isHidden = !results.isEmpty
        scroll.isHidden = results.isEmpty
        if results.isEmpty {
            if panel.isVisible, emptyMessage.stringValue != lastAnnouncement {
                announce(emptyMessage.stringValue)
            }
        } else {
            lastAnnouncement = nil
        }
        // A background refresh must not wipe an error the user is still reading.
        if !preservingSelection { resetFooterHints() }

        var frame = panel.frame
        let layout = appearance.layout
        let height = layout.height(resultCount: results.count)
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

    private var shouldUseFloatingSelection: Bool {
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
        updateSelectionAction()
    }

    private func actionTitle(for result: LauncherResult) -> String {
        switch result {
        case let .application(app): runningApplication(for: app) != nil ? "Switch" : "Open"
        case .systemSetting, .settings, .clipboardHistory: "Open"
        case .clipboardEntry: "Copy"
        }
    }

    private func updateSelectionAction() {
        let row = table.selectedRow
        let hasSelection = results.indices.contains(row)
        let action = hasSelection ? actionTitle(for: results[row]) : (showingClipboard ? "Copy" : "Open")
        openTrigger.isEnabled = hasSelection
        openTrigger.titleText = action
    }

    private func runningApplication(for app: Application) -> NSRunningApplication? {
        runningApps.application(for: app.resolvedURL)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = LauncherResultRow()
        view.theme = appearance.theme
        view.usesFloatingSelection = shouldUseFloatingSelection
        return view
    }

    private func icon(for app: Application, row: Int) -> NSImage? {
        let key = app.url as NSURL
        if let cached = icons.object(forKey: key) { return cached }
        guard pendingIconURLs.insert(app.url).inserted else { return nil }
        let url = app.url
        let iconSize = appearance.layout.iconSize
        iconQueue.async { [weak self] in
            let raw = NSWorkspace.shared.icon(forFile: url.path)
            let scaled = NSImage(size: NSSize(width: iconSize, height: iconSize), flipped: false) { rect in
                raw.draw(in: rect)
                return true
            }
            let cost = Int(iconSize * iconSize * 4 * 4)
            DispatchQueue.main.async {
                guard let self else { return }
                self.pendingIconURLs.remove(url)
                self.icons.setObject(scaled, forKey: key, cost: cost)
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
        }
        return nil
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let result = results[row]
        let cell = tableView.makeView(withIdentifier: LauncherResultCell.reuseIdentifier, owner: self)
            as? LauncherResultCell ?? LauncherResultCell(frame: .zero)
        let isSelected = tableView.selectedRow == row
        let shortcutNumber = row < 6 ? row + 1 : nil
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched = query.isEmpty ? Set<Int>() : Set(result.matchedIndices(for: query))
        switch result {
        case let .application(app):
            let appIcon = icon(for: app, row: row)
            let isRunning = runningApplication(for: app) != nil
            cell.display(name: result.name, matchedIndices: matched, location: app.location, icon: appIcon,
                         tooltip: app.url.path, isRunning: isRunning,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case let .systemSetting(pane):
            let icon = paneIcons[pane.extensionID] ?? {
                let image = pane.iconImage()
                paneIcons[pane.extensionID] = image
                return image
            }()
            let subtitle: String
            if let alias = result.matchedAlias(for: query), !pane.section.localizedCaseInsensitiveContains(alias) {
                subtitle = "\(pane.section) · \(alias)"
            } else {
                subtitle = pane.section
            }
            cell.display(name: pane.name, matchedIndices: matched, location: subtitle, icon: icon,
                         tooltip: pane.url.absoluteString, isRunning: false,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case .settings:
            let isLight = appearance.theme.resolvedIsLight(for: panel.effectiveAppearance)
            let icon: NSImage
            if let cached = settingsIconCache, cached.theme == appearance.theme, cached.isLight == isLight {
                icon = cached.image
            } else {
                icon = MidnightPeek.settingsRowIcon(theme: appearance.theme)
                settingsIconCache = (appearance.theme, isLight, icon)
            }
            cell.display(name: result.name, matchedIndices: matched, location: "Preferences", icon: icon,
                         tooltip: nil, isRunning: false, shortcutNumber: shortcutNumber,
                         isSelected: isSelected, appearance: appearance)
        case .clipboardHistory:
            cell.display(name: result.name, matchedIndices: matched, location: "Command",
                         icon: clipboardCommandIcon, tooltip: nil, isRunning: false,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case let .clipboardEntry(text):
            let preview = LauncherResult.clipboardPreview(for: text, query: query)
            cell.display(name: preview, matchedIndices: matched, location: clipboard.summary(for: text),
                         icon: clipboardEntryIcon, tooltip: text, isRunning: false,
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

    private func recordPick(_ result: LauncherResult, query: String) {
        history.record(result, for: query)
        resultsWarmForEmptyAppMode = false
        if !panel.isVisible { scheduleOffscreenPrepare() }
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.psst.set(data, forKey: Self.historyKey)
        }
    }
}

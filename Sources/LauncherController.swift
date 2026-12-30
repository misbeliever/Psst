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
    let expandKey = KeycapView("→")
    let expandLabel = NSTextField(labelWithString: "Expand")
    let firstLaunchPrefix = NSTextField(labelWithString: "Press")
    let firstLaunchKey = KeycapView(LauncherShortcut.standard.displayName)
    let firstLaunchSuffix = NSTextField(labelWithString: "anytime")
    let navGroup = NSStackView()
    let closeGroup = NSStackView()
    let expandGroup = NSStackView()
    let firstLaunchHintGroup = NSStackView()
    let statusMessage = NSTextField(labelWithString: "")
    let openTrigger = FooterActionButton()
    let clipboardPreview = ClipboardPreviewView()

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
    let iconStore = IconStore()
    private var folderWatcher: ApplicationFolderWatcher?
    lazy var statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var openMenuItem: NSMenuItem?
    private var resetPositionMenuItem: NSMenuItem?
    private var updateMenuItem: NSMenuItem?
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
    var shortcut = PreferencesStore.loadShortcut()
    lazy var onShortcutUnavailable: () -> Void = { [weak self] in self?.showSettings() }
    lazy var signInDate = LoginItem.signInDate()
    private var ignoredSignInOpen = false
    // Tests replace these so they never open or quit a real app.
    var launchApplication: (URL, NSWorkspace.OpenConfiguration, @escaping (Error?) -> Void) -> Void = { url, config, done in
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in done(error) }
    }
    var openUpgrade: (URL, NSWorkspace.OpenConfiguration, @escaping (Bool, Error?) -> Void) -> Void = { url, config, done in
        NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
            DispatchQueue.main.async { done(app != nil, error) }
        }
    }
    var quit: () -> Void = { NSApp.terminate(nil) }
    lazy var dimStatusIcon: (Bool) -> Void = { [weak self] updating in
        self?.statusItem.button?.appearsDisabled = updating
        self?.statusItem.button?.toolTip = updating ? "Updating Psst…" : nil
    }
    var showMessage: (String, String) -> Void = { title, text in
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
    /// Only a formula install can update itself. Homebrew updates the cask, and macOS then blocks it until approved.
    lazy var homebrewUpdate = HomebrewInstallation(app: Bundle.main.bundleURL).map(HomebrewUpdate.init)
    static let updatedArgument = "--updated"
    var terminateApplication: (NSRunningApplication) -> Bool = { $0.terminate() }
    var revealInFinder: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    var copyPathToPasteboard: (String) -> Bool = { path in
        let pb = NSPasteboard.general
        pb.clearContents()
        return pb.setString(path, forType: .string)
    }
    let clipboard = ClipboardHistory()
    var showingClipboard = false
    var openedDirectlyInClipboard = false
    var activeModifierFlags: NSEvent.ModifierFlags = []
    var clipboardPreviewOpen = false
    var firstLaunchHintText: String?
    private var pendingFirstLaunchPresentation = false
    var settingsLoaded = false
    var previewingFromSettings = false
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
    var lastAnnouncement: String?
    var lastShortcutAnchorRow = 0
    var pendingLaunchID: UUID?
    let measure = CommandLine.arguments.contains("--measure")
    var history = PreferencesStore.loadHistory()
    var choices = PreferencesStore.loadChoices()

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
        let openItem = NSMenuItem(title: "Open Psst (\(shortcut.displayName))", action: #selector(toggleFromMenu), keyEquivalent: "")
        openItem.target = self
        openMenuItem = openItem
        let resetPosItem = NSMenuItem(title: "Reset Window Position", action: #selector(resetWindowPosition), keyEquivalent: "")
        resetPosItem.target = self
        resetPosItem.isHidden = PreferencesStore.loadTopLeft() == nil
        resetPositionMenuItem = resetPosItem
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(openItem)
        menu.addItem(resetPosItem)
        menu.addItem(settingsItem)
        if let updateItem = makeUpdateItem() { menu.addItem(updateItem) }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Psst", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        hotKeys.onMainPressed = { [weak self] receivedAt in self?.toggle(receivedAt: receivedAt) }
        hotKeys.onClipboardPressed = { [weak self] in self?.openClipboard() }
        registerHotKeys()
        if !measure, !PreferencesStore.hasShownFirstLaunch(), hotKeys.isMainRegistered {
            PreferencesStore.markFirstLaunchShown()
            pendingFirstLaunchPresentation = true
        }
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
        if CommandLine.arguments.contains(Self.updatedArgument) {
            DispatchQueue.main.async { self.showMessage("Psst is updated", "You now have version \(Self.version).") }
        }
    }

    private func startFolderWatchers() {
        guard folderWatcher == nil else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = ["/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
                     home.appendingPathComponent("Applications").path]
        folderWatcher = ApplicationFolderWatcher(paths: paths) { [weak self] in
            self?.refreshApplications(force: true)
        }
    }

    func updateMenuItems() {
        openMenuItem?.title = "Open Psst (\(shortcut.displayName))"
        resetPositionMenuItem?.isHidden = PreferencesStore.loadTopLeft() == nil
    }

    @objc func resetWindowPosition() {
        PreferencesStore.clearTopLeft()
        updateMenuItems()
        guard panel.isVisible,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else {
            return
        }
        let area = screen.visibleFrame
        let targetOrigin = NSPoint(x: area.midX - panel.frame.width / 2,
                                   y: max(area.minY, area.midY + 120 - panel.frame.height))
        panel.lastDragOrigin = nil
        panel.setFrameOrigin(targetOrigin)
    }

    func registerHotKeys() {
        if hotKeys.install() { _ = hotKeys.registerMain(shortcut) }
        _ = registerClipboardShortcut()
        // Without its shortcut Psst looks dead. Settings shows the problem and lets the user pick another.
        if !hotKeys.isMainRegistered { onShortcutUnavailable() }
    }

    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    func makeUpdateItem() -> NSMenuItem? {
        guard homebrewUpdate != nil else { return nil }
        let item = NSMenuItem(title: "Update Psst…", action: #selector(updatePsst), keyEquivalent: "")
        item.target = self
        updateMenuItem = item
        return item
    }

    @objc func updatePsst() {
        guard let homebrewUpdate, !homebrewUpdate.isRunning else { return }
        showUpdating(true)
        homebrewUpdate.start { [weak self] result in
            guard let self else { return }
            self.showUpdating(false)
            switch result {
            case .updated(let app): self.restart(into: app, updatedFromMenu: true)
            case .upToDate: self.showMessage("Psst is up to date", "You have the latest version, \(Self.version).")
            case .failed(let reason): self.showMessage("Couldn’t update Psst", reason)
            }
        }
    }

    // An update takes about half a minute, so the dimmed icon shows that it's still going.
    private func showUpdating(_ updating: Bool) {
        updateMenuItem?.title = updating ? "Updating Psst…" : "Update Psst…"
        updateMenuItem?.action = updating ? nil : #selector(updatePsst)
        dimStatusIcon(updating)
    }

    func watchHomebrewUpgrades() {
        upgradeMonitor = homebrewUpdate?.installation.watchUpgrades { [weak self] app in
            // Homebrew is still working at this point. An update from the menu restarts Psst once it's done.
            guard let self, self.homebrewUpdate?.isRunning != true else { return }
            self.restart(into: app, updatedFromMenu: false)
        }
    }

    private func restart(into app: URL, updatedFromMenu: Bool) {
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == Bundle.main.bundleIdentifier else { return }
        upgradeMonitor?.cancel()
        hotKeys.unregisterAll()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.createsNewApplicationInstance = true
        if updatedFromMenu { config.arguments = [Self.updatedArgument] }
        openUpgrade(app, config) { [weak self] opened, error in
            guard let self else { return }
            if opened { return self.quit() }
            self.registerHotKeys()
            self.watchHomebrewUpgrades()
            self.showMessage("Psst is updated but couldn’t reopen", error?.localizedDescription ?? "Quit Psst and open it again.")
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
        guard hotKeys.install(),
              hotKeys.registerMain(candidate),
              PreferencesStore.saveShortcut(candidate) else { return false }
        shortcut = candidate
        updateMenuItems()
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
        folderWatcher?.stop()
        folderWatcher = nil
        runningApps.stop()
        hotKeys.unregisterAll()
        clipboard.stop()
        clipboard.flushPersistence()
        PreferencesStore.flush()
    }

    @objc func toggleFromMenu() { toggle(receivedAt: GetCurrentEventTime()) }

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
        presentPanel(receivedAt: receivedAt, clipboardMode: clipboardMode, preserveFirstLaunchHint: false)
    }

    func presentPanel(receivedAt: EventTime, clipboardMode: Bool, preserveFirstLaunchHint: Bool) {
        let t0 = measure ? GetCurrentEventTime() : 0
        prepareForPresentation(clipboardMode: clipboardMode, preserveFirstLaunchHint: preserveFirstLaunchHint)
        let tResults = measure ? GetCurrentEventTime() : 0
        let screens = NSScreen.screens
        var targetOrigin: NSPoint?
        if let topLeft = PreferencesStore.loadTopLeft(),
           let screen = screens.first(where: {
               $0.frame.contains(NSPoint(x: topLeft.x + 1, y: topLeft.y - 1))
           }) {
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

    func prepareForPresentation(clipboardMode: Bool, preserveFirstLaunchHint: Bool = false) {
        // A previous launch may still finish, but its error belongs to the old search.
        pendingLaunchID = nil
        previewingFromSettings = false
        openedDirectlyInClipboard = clipboardMode
        activeModifierFlags = []
        clipboardPreviewOpen = false
        clipboardPreview.isHidden = true
        if !preserveFirstLaunchHint { firstLaunchHintText = nil }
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

    func openClipboard() {
        guard clipboard.isEnabled else { showSettings(); return }
        clipboard.capture()
        toggle(receivedAt: GetCurrentEventTime(), clipboardMode: true)
    }

    func setClipboardMode(_ enabled: Bool) {
        showingClipboard = enabled
        if enabled { firstLaunchHintText = nil }
        if !enabled {
            openedDirectlyInClipboard = false
            clipboardPreviewOpen = false
            clipboardPreview.isHidden = true
        }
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

    func windowDidMove(_ notification: Notification) {
        let frame = panel.frame
        guard let lastOrigin = panel.lastDragOrigin, lastOrigin != frame.origin else { return }
        panel.lastDragOrigin = frame.origin
        PreferencesStore.saveTopLeft(NSPoint(x: frame.minX, y: frame.maxY))
        updateMenuItems()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !previewingFromSettings else { return }
        activeModifierFlags = []
        clipboardPreviewOpen = false
        clipboardPreview.isHidden = true
        firstLaunchHintText = nil
        panel.orderOut(nil)
        scheduleOffscreenPrepare()
    }

    func dismiss() {
        previewingFromSettings = false
        openedDirectlyInClipboard = false
        activeModifierFlags = []
        clipboardPreviewOpen = false
        clipboardPreview.isHidden = true
        firstLaunchHintText = nil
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
        if !force, folderWatcher?.isWatching == true, lastApplicationRefresh > 0 {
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
        if applications != self.applications {
            self.applications = applications
            resultsWarmForEmptyAppMode = false
            updateResults(preservingSelection: true)
        }
        if pendingFirstLaunchPresentation {
            pendingFirstLaunchPresentation = false
            if !panel.isVisible && !(settingsLoaded && settings.isVisible) {
                firstLaunchHintText = shortcut.displayName
                presentPanel(receivedAt: GetCurrentEventTime(), clipboardMode: false, preserveFirstLaunchHint: true)
            }
        }
    }
}

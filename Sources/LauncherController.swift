import AppKit
import Carbon.HIToolbox

final class Launcher: NSObject, NSApplicationDelegate, NSTextFieldDelegate, NSTableViewDataSource,
                      NSTableViewDelegate, NSWindowDelegate {
    private let panel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 416),
                                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let surface = LauncherSurface()
    private let searchHeader = NSView()
    private let searchIcon = NSImageView()
    private let search = NSTextField()
    private let clearButton = NSButton()
    private let clipboardPill = ActionPillButton(title: LauncherShortcut.clipboard.displayName,
                                                 symbolName: "clipboard", fontSize: 11.5)
    private let trailingSearchStack = NSStackView()
    private let peekBadge = MidnightPeekMark()
    private let headerDivider = HairlineView()
    private let sectionHeader = NSView()
    private let sectionLabel = NSTextField(labelWithString: "APPLICATIONS")
    private let resultArea = NSView()
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private let selectionPill = SelectionPillView()
    private var suppressNextSelectionSlide = true
    private let emptyMessage = NSTextField(labelWithString: "")
    private let footerDivider = HairlineView()
    private let footer = FooterWashView()
    private let hintStack = NSStackView()
    private let navigateKey = KeycapView("↑↓")
    private let navigateLabel = NSTextField(labelWithString: "Navigate")
    private let closeKey = KeycapView("Esc")
    private let closeLabel = NSTextField(labelWithString: "Close")
    private let clipboardKey = KeycapView(LauncherShortcut.clipboard.displayName)
    private let clipboardHintLabel = NSTextField(labelWithString: "Clipboard")
    private let clipboardHintGroup = NSStackView()
    private let statusMessage = NSTextField(labelWithString: "")
    private let openTrigger = FooterActionButton()

    private lazy var headerHeight = searchHeader.heightAnchor.constraint(equalToConstant: appearance.layout.searchHeight)
    private lazy var sectionHeight = sectionHeader.heightAnchor.constraint(equalToConstant: appearance.layout.sectionHeight)
    private lazy var footerHeight = footer.heightAnchor.constraint(equalToConstant: appearance.layout.footerHeight)
    private lazy var searchLeading = searchIcon.leadingAnchor.constraint(equalTo: searchHeader.leadingAnchor, constant: 18)
    private lazy var searchTrailing = searchHeader.trailingAnchor.constraint(equalTo: trailingSearchStack.trailingAnchor, constant: 16)
    private lazy var searchIconWidth = searchIcon.widthAnchor.constraint(equalToConstant: 20)
    private lazy var peekWidth = peekBadge.widthAnchor.constraint(equalToConstant: 24)
    private lazy var peekHeight = peekBadge.heightAnchor.constraint(equalToConstant: 24)
    private lazy var scrollLeading = scroll.leadingAnchor.constraint(equalTo: resultArea.leadingAnchor, constant: 10)
    private lazy var scrollTrailing = resultArea.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: 10)
    private lazy var scrollTop = scroll.topAnchor.constraint(equalTo: resultArea.topAnchor, constant: 4)
    private lazy var scrollBottom = resultArea.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8)
    private lazy var sectionLeading = sectionLabel.leadingAnchor.constraint(equalTo: sectionHeader.leadingAnchor, constant: 18)
    private lazy var footerLeading = hintStack.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 16)
    private lazy var footerTrailing = footer.trailingAnchor.constraint(equalTo: openTrigger.trailingAnchor, constant: 16)

    private var appearance = LauncherAppearance(defaults: .standard)
    private let icons = NSCache<NSURL, NSImage>()
    private var paneIcons: [String: NSImage] = [:]
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var applications: [Application] = []
    private var results: [LauncherResult] = []
    private var renderedQuery: String?
    private var renderedClipboardMode = false
    private var needsTableReload = true
    private var resultsWarmForEmptyAppMode = false
    private var runningAppsByURL: [URL: NSRunningApplication] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var lastApplicationRefresh: TimeInterval = 0
    private static let applicationRefreshInterval: TimeInterval = 30
    private var hotKey: EventHotKeyRef?
    private var hotKeyID: UInt32 = 0
    private var shortcut = UserDefaults.standard.data(forKey: "launcherShortcut")
        .flatMap { try? JSONDecoder().decode(LauncherShortcut.self, from: $0) } ?? .standard
    private let clipboard = ClipboardHistory()
    private var showingClipboard = false
    private var clipboardHotKey: EventHotKeyRef?
    private var settingsLoaded = false
    private var previewingFromSettings = false
    private var settingsIconCache: (theme: LauncherTheme, image: NSImage)?
    private lazy var settings: ShortcutSettings = {
        let controller = ShortcutSettings(
            update: { [weak self] in self?.setShortcut($0) ?? false },
            updateAppearance: { [weak self] in self?.setAppearance($0) },
            clipboard: clipboard,
            updateClipboard: { [weak self] in self?.handleClipboardPreferenceChange() ?? false }
        )
        controller.onClose = { [weak self] in self?.endSettingsPreview() }
        return controller
    }()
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
            guard let self else { return }
            if self.panel.isVisible, self.showingClipboard {
                self.updateResults()
            }
            if self.settingsLoaded {
                self.settings.refreshClipboardState(shortcutRegistered: self.clipboardHotKey != nil)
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
        observeRunningApplications()
        refreshApplications(force: true)
    }

    private func observeRunningApplications() {
        syncRunningApplications()
        let center = NSWorkspace.shared.notificationCenter
        let launchObserver = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let url = app.bundleURL?.standardizedFileURL else { return }
            self.runningAppsByURL[url] = app
            if app.activationPolicy == .regular, !self.applications.contains(where: { $0.url == url }) {
                self.refreshApplications(force: true)
            } else if self.panel.isVisible, !self.showingClipboard {
                self.refreshRunningIndicators()
            }
        }
        let terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.syncRunningApplications()
            if self.panel.isVisible, !self.showingClipboard {
                self.refreshRunningIndicators()
            }
        }
        workspaceObservers = [launchObserver, terminateObserver]
    }

    private func syncRunningApplications() {
        var map: [URL: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            guard let url = app.bundleURL?.standardizedFileURL else { continue }
            map[url] = app
        }
        runningAppsByURL = map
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
        if clipboard.isEnabled, candidate.conflicts(with: .clipboard) { return false }
        if hotKey != nil, candidate.conflicts(with: shortcut) { return true }
        guard let data = try? JSONEncoder().encode(candidate), registerShortcut(candidate) else { return false }
        shortcut = candidate
        UserDefaults.standard.set(data, forKey: "launcherShortcut")
        return true
    }

    @objc private func showSettings() {
        dismiss()
        // Let the nonactivating launcher release keyboard focus before raising Settings.
        DispatchQueue.main.async {
            self.settingsLoaded = true
            self.settings.show(shortcut: self.shortcut, isRegistered: self.hotKey != nil,
                               appearance: self.appearance, clipboardShortcutRegistered: self.clipboardHotKey != nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isVisible { toggleFromMenu() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers { center.removeObserver(observer) }
        workspaceObservers.removeAll()
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let clipboardHotKey { UnregisterEventHotKey(clipboardHotKey) }
        clipboard.stop()
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    private func configurePanel() {
        panel.handleKey = { [weak self] event in self?.handlePanelKey(event) ?? false }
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

        surface.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            surface.topAnchor.constraint(equalTo: backdrop.topAnchor),
            surface.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor)
        ])

        // Top unified search bar
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        searchIcon.translatesAutoresizingMaskIntoConstraints = false

        search.placeholderString = "Search apps…"
        search.setAccessibilityLabel("Search apps")
        search.delegate = self
        search.isBezeled = false
        search.isBordered = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.lineBreakMode = .byTruncatingTail
        search.translatesAutoresizingMaskIntoConstraints = false

        clearButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear search")
        clearButton.isBordered = false
        clearButton.target = self
        clearButton.action = #selector(clearSearch)
        clearButton.setAccessibilityLabel("Clear search")
        clearButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.isHidden = true

        clipboardPill.target = self
        clipboardPill.action = #selector(toggleClipboardFromPill)
        clipboardPill.toolTip = "Clipboard History (\(LauncherShortcut.clipboard.displayName))"
        clipboardPill.setAccessibilityLabel("Toggle Clipboard History")
        clipboardPill.translatesAutoresizingMaskIntoConstraints = false

        peekBadge.target = self
        peekBadge.action = #selector(showSettings)
        peekBadge.translatesAutoresizingMaskIntoConstraints = false

        for view in [clearButton, clipboardPill, peekBadge] as [NSView] {
            trailingSearchStack.addArrangedSubview(view)
        }
        trailingSearchStack.orientation = .horizontal
        trailingSearchStack.alignment = .centerY
        trailingSearchStack.spacing = 8
        trailingSearchStack.translatesAutoresizingMaskIntoConstraints = false

        searchHeader.translatesAutoresizingMaskIntoConstraints = false
        searchHeader.addSubview(searchIcon)
        searchHeader.addSubview(search)
        searchHeader.addSubview(trailingSearchStack)
        NSLayoutConstraint.activate([
            headerHeight,
            searchLeading,
            searchIcon.centerYAnchor.constraint(equalTo: searchHeader.centerYAnchor),
            searchIconWidth,
            search.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 10),
            search.trailingAnchor.constraint(equalTo: trailingSearchStack.leadingAnchor, constant: -10),
            search.centerYAnchor.constraint(equalTo: searchHeader.centerYAnchor),
            trailingSearchStack.centerYAnchor.constraint(equalTo: searchHeader.centerYAnchor),
            searchTrailing,
            clearButton.widthAnchor.constraint(equalToConstant: 20),
            clearButton.heightAnchor.constraint(equalToConstant: 20),
            peekWidth,
            peekHeight
        ])

        // Quiet section header
        sectionHeader.translatesAutoresizingMaskIntoConstraints = false
        sectionLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        sectionLabel.translatesAutoresizingMaskIntoConstraints = false
        sectionHeader.addSubview(sectionLabel)
        NSLayoutConstraint.activate([
            sectionHeight,
            sectionLeading,
            sectionLabel.bottomAnchor.constraint(equalTo: sectionHeader.bottomAnchor, constant: -2)
        ])

        // Results table
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("App"))
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.intercellSpacing = .zero
        table.style = .plain
        table.backgroundColor = .clear
        table.wantsLayer = true
        table.setAccessibilityLabel("Applications")
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelection)
        selectionPill.isHidden = true
        table.addSubview(selectionPill, positioned: .below, relativeTo: nil)

        scroll.documentView = table
        scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        emptyMessage.translatesAutoresizingMaskIntoConstraints = false
        emptyMessage.font = .systemFont(ofSize: 13, weight: .medium)
        resultArea.translatesAutoresizingMaskIntoConstraints = false
        resultArea.addSubview(scroll)
        resultArea.addSubview(emptyMessage)
        NSLayoutConstraint.activate([
            scrollLeading,
            scrollTrailing,
            scrollTop,
            scrollBottom,
            emptyMessage.centerXAnchor.constraint(equalTo: resultArea.centerXAnchor),
            emptyMessage.centerYAnchor.constraint(equalTo: resultArea.centerYAnchor)
        ])

        // Sculpted footer bar with tactile keycaps
        for label in [navigateLabel, closeLabel, clipboardHintLabel, statusMessage] {
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.lineBreakMode = .byTruncatingTail
        }
        statusMessage.isHidden = true

        let navGroup = NSStackView(views: [navigateKey, navigateLabel])
        navGroup.orientation = .horizontal
        navGroup.alignment = .centerY
        navGroup.spacing = 6

        let closeGroup = NSStackView(views: [closeKey, closeLabel])
        closeGroup.orientation = .horizontal
        closeGroup.alignment = .centerY
        closeGroup.spacing = 6

        clipboardHintGroup.orientation = .horizontal
        clipboardHintGroup.alignment = .centerY
        clipboardHintGroup.spacing = 6
        clipboardHintGroup.addArrangedSubview(clipboardKey)
        clipboardHintGroup.addArrangedSubview(clipboardHintLabel)

        hintStack.orientation = .horizontal
        hintStack.alignment = .centerY
        hintStack.spacing = 14
        hintStack.addArrangedSubview(navGroup)
        hintStack.addArrangedSubview(closeGroup)
        hintStack.addArrangedSubview(clipboardHintGroup)
        hintStack.addArrangedSubview(statusMessage)
        hintStack.translatesAutoresizingMaskIntoConstraints = false

        openTrigger.target = self
        openTrigger.action = #selector(openSelection)
        openTrigger.translatesAutoresizingMaskIntoConstraints = false

        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(hintStack)
        footer.addSubview(openTrigger)
        NSLayoutConstraint.activate([
            footerHeight,
            footerLeading,
            hintStack.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            hintStack.trailingAnchor.constraint(lessThanOrEqualTo: openTrigger.leadingAnchor, constant: -14),
            footerTrailing,
            openTrigger.centerYAnchor.constraint(equalTo: footer.centerYAnchor)
        ])

        for view in [searchHeader, headerDivider, sectionHeader, resultArea, footerDivider, footer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            surface.addSubview(view)
        }
        NSLayoutConstraint.activate([
            searchHeader.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            searchHeader.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            searchHeader.topAnchor.constraint(equalTo: surface.topAnchor),

            headerDivider.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            headerDivider.topAnchor.constraint(equalTo: searchHeader.bottomAnchor),

            sectionHeader.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            sectionHeader.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            sectionHeader.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),

            resultArea.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            resultArea.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            resultArea.topAnchor.constraint(equalTo: sectionHeader.bottomAnchor),

            footerDivider.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            footerDivider.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            footerDivider.topAnchor.constraint(equalTo: resultArea.bottomAnchor),

            footer.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
            footer.topAnchor.constraint(equalTo: footerDivider.bottomAnchor),
            footer.bottomAnchor.constraint(equalTo: surface.bottomAnchor)
        ])

        icons.countLimit = 96
        applyAppearance()
    }

    private func setAppearance(_ selection: LauncherAppearance) {
        guard selection != appearance else { return }
        let layoutChanged = selection.layout != appearance.layout
        let themeChanged = selection.theme != appearance.theme
        let slideChanged = selection.animateSelection != appearance.animateSelection
        appearance = selection
        selection.save(to: .standard)
        applyAppearance()
        if settingsLoaded, settings.isVisible, !panel.isVisible {
            showSettingsPreview()
            return
        }
        if panel.isVisible {
            if layoutChanged {
                updateResults()
                if previewingFromSettings { positionPreviewNextToSettings() }
            } else if themeChanged || slideChanged {
                let selected = table.selectedRow
                suppressNextSelectionSlide = true
                table.reloadData()
                if results.indices.contains(selected) {
                    table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
                }
                syncSelectionPill(animated: false)
            }
        }
    }

    private func showSettingsPreview() {
        previewingFromSettings = true
        setClipboardMode(false)
        updateResults()
        positionPreviewNextToSettings()
        panel.orderFront(nil)
        panel.displayIfNeeded()
        refreshApplications()
    }

    private func positionPreviewNextToSettings() {
        guard settingsLoaded, let area = (settings.windowScreen ?? NSScreen.main)?.visibleFrame else { return }
        let sFrame = settings.windowFrame
        let size = panel.frame.size
        let gap: CGFloat = 18
        var x = sFrame.minX - size.width - gap
        if x < area.minX + 12 {
            x = min(area.maxX - size.width - 12, sFrame.maxX + gap)
        }
        x = max(area.minX + 12, x)
        let y = max(area.minY + 12, min(sFrame.maxY - size.height, area.maxY - size.height - 12))
        panel.lastDragOrigin = nil
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func endSettingsPreview() {
        guard previewingFromSettings else { return }
        previewingFromSettings = false
        panel.orderOut(nil)
    }

    private func applyAppearance() {
        needsTableReload = true
        resultsWarmForEmptyAppMode = false
        let layout = appearance.layout
        let theme = appearance.theme
        let palette = theme.palette
        let compact = layout == .compact

        panel.appearance = theme.appearance
        panel.contentView?.layer?.cornerRadius = layout.cornerRadius

        surface.theme = theme
        surface.opacity = appearance.opacity
        surface.cornerRadius = layout.cornerRadius

        headerHeight.constant = layout.searchHeight
        sectionHeight.constant = layout.sectionHeight
        sectionHeader.isHidden = compact
        footerHeight.constant = layout.footerHeight

        searchLeading.constant = compact ? 14 : 18
        searchTrailing.constant = compact ? 12 : 16
        searchIconWidth.constant = compact ? 16 : 20
        searchIcon.symbolConfiguration = .init(pointSize: compact ? 14 : 17, weight: .medium)
        searchIcon.contentTintColor = palette.subtext
        peekWidth.constant = compact ? 19 : 22
        peekHeight.constant = compact ? 19 : 22

        search.font = .systemFont(ofSize: compact ? 16 : 21, weight: .regular)
        search.textColor = palette.text
        updateSearchPlaceholder()
        applyFieldEditorCaretColor()

        clearButton.contentTintColor = palette.muted
        clipboardPill.theme = theme
        peekBadge.theme = theme
        headerDivider.theme = theme
        footerDivider.theme = theme
        footer.theme = theme
        footer.opacity = appearance.opacity

        scrollLeading.constant = layout.horizontalInset
        scrollTrailing.constant = layout.horizontalInset
        scrollTop.constant = layout.listTopPadding
        scrollBottom.constant = layout.listBottomPadding
        sectionLeading.constant = compact ? 14 : 18
        footerLeading.constant = compact ? 12 : 16
        footerTrailing.constant = compact ? 12 : 16

        emptyMessage.textColor = palette.subtext
        statusMessage.textColor = palette.subtext
        for label in [navigateLabel, closeLabel, clipboardHintLabel] {
            label.textColor = palette.subtext
        }
        for keycap in [navigateKey, closeKey, clipboardKey] {
            keycap.theme = theme
            keycap.fontSize = compact ? 10 : 10.5
        }
        openTrigger.theme = theme
        openTrigger.isCompact = compact
        selectionPill.theme = theme
        table.rowHeight = layout.rowHeight

        updateSectionHeaderText()
        updateClipboardChromeVisibility()
    }

    private func updateSearchPlaceholder() {
        let prompt = showingClipboard ? "Search clipboard history…" : "Search apps…"
        let font = NSFont.systemFont(ofSize: appearance.layout == .compact ? 16 : 21, weight: .regular)
        search.placeholderAttributedString = NSAttributedString(
            string: prompt,
            attributes: [.foregroundColor: appearance.theme.palette.muted.withAlphaComponent(0.75), .font: font]
        )
        search.setAccessibilityLabel(prompt)
    }

    private func applyFieldEditorCaretColor() {
        if let editor = search.currentEditor() as? NSTextView {
            editor.insertionPointColor = appearance.theme.palette.accent
        }
    }

    private func updateClipboardChromeVisibility() {
        let enabled = clipboard.isEnabled
        clipboardPill.isHidden = !enabled
        clipboardPill.isActive = showingClipboard
        clipboardHintGroup.isHidden = !enabled || showingClipboard || appearance.layout == .compact
    }

    private func updateSectionHeaderText() {
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let title: String
        if showingClipboard {
            title = "CLIPBOARD HISTORY"
        } else if !query.isEmpty {
            title = "RESULTS"
        } else if !history.isEmpty {
            title = "RECENT"
        } else {
            title = "APPLICATIONS"
        }
        sectionLabel.attributedStringValue = NSAttributedString(
            string: title,
            attributes: [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: appearance.theme.palette.muted.withAlphaComponent(0.85),
                .kern: 0.9
            ]
        )
    }

    @objc private func toggleFromMenu() { toggle(receivedAt: GetCurrentEventTime()) }

    @objc private func toggleClipboardFromPill() {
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
        previewingFromSettings = false
        panel.lastDragOrigin = nil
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
        let tResults = measure ? GetCurrentEventTime() : 0
        let screens = NSScreen.screens
        let savedPosition = UserDefaults.standard.array(forKey: positionKey) as? [Double]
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

    private func openClipboard() {
        guard clipboard.isEnabled else { showSettings(); return }
        clipboard.capture()
        toggle(receivedAt: GetCurrentEventTime(), clipboardMode: true)
    }

    private func setClipboardMode(_ enabled: Bool) {
        showingClipboard = enabled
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

    private func handlePanelKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers.isEmpty, event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
            openSelection()
            return true
        }
        if modifiers == .command, !event.isARepeat {
            if event.keyCode == UInt16(kVK_ANSI_Comma) {
                showSettings()
                return true
            }
            if let index = Self.quickLaunchKeyCodes.firstIndex(of: event.keyCode),
               results.indices.contains(index) {
                table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
                table.scrollRowToVisible(index)
                openSelection()
                return true
            }
        }
        guard showingClipboard else { return false }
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

    func windowDidResignKey(_ notification: Notification) {
        guard !previewingFromSettings else { return }
        panel.orderOut(nil)
        scheduleOffscreenPrepare()
    }

    private func dismiss() {
        previewingFromSettings = false
        panel.orderOut(nil)
        scheduleOffscreenPrepare()
    }

    private func scheduleOffscreenPrepare() {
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

    private func refreshApplications(force: Bool = false) {
        guard !refreshing else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastApplicationRefresh >= Self.applicationRefreshInterval else { return }
        lastApplicationRefresh = now
        refreshing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let applications = Application.installed()
            DispatchQueue.main.async {
                self.refreshing = false
                guard applications != self.applications else { return }
                self.applications = applications
                self.resultsWarmForEmptyAppMode = false
                self.updateResults()
            }
        }
    }

    func controlTextDidBeginEditing(_ obj: Notification) { applyFieldEditorCaretColor() }
    func controlTextDidChange(_ notification: Notification) { updateResults() }

    @objc private func clearSearch() {
        search.stringValue = ""
        panel.makeFirstResponder(search)
        applyFieldEditorCaretColor()
        updateResults()
    }

    private func showTransientError(_ message: String) {
        statusMessage.stringValue = message
        statusMessage.isHidden = false
        for view in hintStack.arrangedSubviews where view !== statusMessage {
            view.isHidden = true
        }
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
            closeLabel.stringValue = "Back"
        } else {
            navigateKey.text = "↑↓"
            navigateLabel.stringValue = "Navigate"
            closeKey.text = "Esc"
            closeLabel.stringValue = "Close"
        }
        updateClipboardChromeVisibility()
    }

    private func updateResults() {
        clearButton.isHidden = search.stringValue.isEmpty
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = showingClipboard && results.indices.contains(table.selectedRow) ? results[table.selectedRow] : nil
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
        resetFooterHints()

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
            suppressNextSelectionSlide = true
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
        syncSelectionPill(animated: false)
        updateSelectionAction()
    }

    private var shouldUseFloatingSelection: Bool {
        appearance.animateSelection && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func syncSelectionPill(animated: Bool) {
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
        guard let running = runningAppsByURL[app.url], !running.isTerminated else { return nil }
        return running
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
        let shortcutNumber = row < 6 ? row + 1 : nil
        let action = actionTitle(for: result)
        let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched = query.isEmpty ? Set<Int>() : Set(result.matchedIndices(for: query))
        switch result {
        case let .application(app):
            let key = app.url as NSURL
            let icon = icons.object(forKey: key) ?? NSWorkspace.shared.icon(forFile: app.url.path)
            icons.setObject(icon, forKey: key)
            let isRunning = runningApplication(for: app) != nil
            cell.display(name: result.name, matchedIndices: matched, location: app.location, icon: icon,
                         tooltip: app.url.path, isRunning: isRunning, actionLabel: action,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case let .systemSetting(pane):
            let icon = paneIcons[pane.extensionID] ?? {
                let image = pane.iconImage()
                paneIcons[pane.extensionID] = image
                return image
            }()
            cell.display(name: pane.name, matchedIndices: matched, location: pane.section, icon: icon,
                         tooltip: pane.url.absoluteString, isRunning: false, actionLabel: action,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case .settings:
            let icon: NSImage
            if let cached = settingsIconCache, cached.theme == appearance.theme {
                icon = cached.image
            } else {
                icon = MidnightPeek.settingsRowIcon(theme: appearance.theme)
                settingsIconCache = (appearance.theme, icon)
            }
            cell.display(name: result.name, matchedIndices: matched, location: "Preferences", icon: icon,
                         tooltip: nil, isRunning: false, actionLabel: action, shortcutNumber: shortcutNumber,
                         isSelected: isSelected, appearance: appearance)
        case .clipboardHistory:
            let icon = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)
            cell.display(name: result.name, matchedIndices: matched, location: "Command",
                         icon: icon, tooltip: nil, isRunning: false, actionLabel: action,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
        case let .clipboardEntry(text):
            let icon = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
            cell.display(name: result.name, matchedIndices: matched, location: ClipboardHistory.summary(for: text),
                         icon: icon, tooltip: text, isRunning: false, actionLabel: action,
                         shortcutNumber: shortcutNumber, isSelected: isSelected, appearance: appearance)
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
        case let .systemSetting(pane):
            dismiss()
            if !NSWorkspace.shared.open(pane.url) {
                if !panel.isVisible { toggleFromMenu() }
                showTransientError("Couldn’t open \(pane.name)")
            }
            return
        case .settings: showSettings(); return
        case .clipboardHistory: openClipboard(); return
        case let .clipboardEntry(text):
            if clipboard.copy(text) { dismiss() }
            else { showTransientError("Couldn’t copy this entry") }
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
                    self.showTransientError(error.localizedDescription)
                } else {
                    self.recordPick(selected, query: query)
                }
            }
        }
    }

    private func recordPick(_ app: Application, query: String) {
        history.record(app, for: query)
        resultsWarmForEmptyAppMode = false
        if !panel.isVisible { scheduleOffscreenPrepare() }
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }
}

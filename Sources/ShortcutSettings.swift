import AppKit
import Carbon.HIToolbox
import ServiceManagement
import UniformTypeIdentifiers

final class ShortcutSettings: NSObject, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 472, height: 476),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
    private let surface = LauncherSurface()
    private let mascot = MidnightPeek()
    private let appTitle = NSTextField(labelWithString: "Psst")
    private let versionPill = VersionPillView(
        "v" + ((Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.1")
    )
    private let appSubtitle = NSTextField(labelWithString: "Quiet, instant app launcher for macOS")

    private let appearanceHeading = NSTextField(labelWithString: "Appearance")
    private let shortcutsHeading = NSTextField(labelWithString: "General")
    private let clipboardHeading = NSTextField(labelWithString: "Clipboard History")

    private let appearanceCard = GlassCardView()
    private let shortcutsCard = GlassCardView()
    private let clipboardCard = GlassCardView()
    private var cardDividers: [HairlineView] = []
    private var primaryLabels: [NSTextField] = []

    private let swatchButtons: [ThemeSwatchButton] = LauncherTheme.allCases.map { ThemeSwatchButton(theme: $0) }
    private let layoutControl = ThemeSegmentedControl(labels: LauncherLayout.allCases.map(\.title))
    private let opacitySliderCell = AccentSliderCell()
    let opacitySlider = NSSlider(value: LauncherAppearance.defaultOpacity,
                                 minValue: LauncherAppearance.minOpacity,
                                 maxValue: LauncherAppearance.maxOpacity,
                                 target: nil, action: nil)
    private let clearGlyph = NSImageView()
    private let solidGlyph = NSImageView()
    let opacityValueLabel = NSTextField(labelWithString: "55%")
    let selectionSlideSwitch = ThemeSwitch()

    private let shortcutKeysStack = NSStackView()
    let recordButton = ThemePushButton(title: "Change…")
    private enum StatusKind { case active, warning, recording }
    private let statusIcon = NSImageView()
    private var currentStatusKind: StatusKind = .active
    private let statusMessage = NSTextField(labelWithString: "")

    let loginSwitch = ThemeSwitch()
    private let loginItem: LoginItem
    let loginInfo = NSTextField(wrappingLabelWithString: "Launch Psst automatically after restart.")

    private let clipboardSwitch = ThemeSwitch()
    private let clipboardInfo = NSTextField(wrappingLabelWithString: "")
    private let clearClipboardButton = ThemePushButton(title: "Clear", isCompact: true)
    private let exclusionsButton = ThemePushButton(title: "Exclude…", isCompact: true)
    let clearOnLockSwitch = ThemeSwitch()
    private let clearOnLockInfo = NSTextField(wrappingLabelWithString: "Deletes all clips when your Mac locks or you log out.")

    private let update: (LauncherShortcut) -> Bool
    private let updateAppearance: (LauncherAppearance) -> Void
    private let clipboard: ClipboardHistory
    private let updateClipboard: () -> Bool
    var onClose: (() -> Void)?
    var isVisible: Bool { window.isVisible }
    var windowFrame: NSRect { window.frame }
    var windowScreen: NSScreen? { window.screen }

    private var monitor: Any?
    private var symbolicHotKeyToken: UnsafeMutableRawPointer?
    private var shortcut = LauncherShortcut.standard
    private var isRegistered = false
    private var currentAppearance = LauncherAppearance(defaults: .psst)

    init(update: @escaping (LauncherShortcut) -> Bool, updateAppearance: @escaping (LauncherAppearance) -> Void,
         clipboard: ClipboardHistory, updateClipboard: @escaping () -> Bool, loginItem: LoginItem = .current) {
        self.loginItem = loginItem
        self.update = update
        self.updateAppearance = updateAppearance
        self.clipboard = clipboard
        self.updateClipboard = updateClipboard
        super.init()

        window.title = "Settings"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.autorecalculatesKeyViewLoop = true
        window.delegate = self

        let backdrop = NSVisualEffectView()
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        window.contentView = backdrop

        surface.drawRim = false
        surface.cornerRadius = 0
        surface.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            surface.topAnchor.constraint(equalTo: backdrop.topAnchor),
            surface.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor)
        ])

        // 1. Hero identity header
        mascot.setAccessibilityElement(false)
        mascot.translatesAutoresizingMaskIntoConstraints = false

        appTitle.font = .systemFont(ofSize: 19, weight: .bold)
        appSubtitle.font = .systemFont(ofSize: 12.5, weight: .regular)
        let titleLine = NSStackView(views: [appTitle, versionPill])
        titleLine.orientation = .horizontal
        titleLine.alignment = .centerY
        titleLine.spacing = 8

        let identityText = NSStackView(views: [titleLine, appSubtitle])
        identityText.orientation = .vertical
        identityText.alignment = .leading
        identityText.spacing = 3

        let heroRow = NSStackView(views: [mascot, identityText])
        heroRow.orientation = .horizontal
        heroRow.alignment = .centerY
        heroRow.spacing = 14

        // 2. Appearance card
        let themeLabel = makePrimaryLabel("Theme")
        for (index, swatch) in swatchButtons.enumerated() {
            swatch.target = self
            swatch.action = #selector(selectThemeSwatch(_:))
            swatch.onMoveSelection = { [weak self] delta in
                guard let self else { return }
                let count = self.swatchButtons.count
                let nextIndex = (index + delta + count) % count
                let next = self.swatchButtons[nextIndex]
                self.window.makeFirstResponder(next)
                self.selectThemeSwatch(next)
            }
        }
        let swatchStack = NSStackView(views: swatchButtons)
        swatchStack.orientation = .horizontal
        swatchStack.alignment = .centerY
        swatchStack.spacing = 8
        let themeRow = makeCardRow(left: themeLabel, right: swatchStack)

        let modeLabel = makePrimaryLabel("Window mode")
        layoutControl.target = self
        layoutControl.action = #selector(changeAppearance)
        layoutControl.setAccessibilityLabel("Window mode")
        layoutControl.setAccessibilityTitleUIElement(modeLabel)
        let modeRow = makeCardRow(left: modeLabel, right: layoutControl)

        let opacityLabel = makePrimaryLabel("Glass opacity")
        clearGlyph.image = NSImage(systemSymbolName: "square.dashed", accessibilityDescription: nil)
        clearGlyph.symbolConfiguration = .init(pointSize: 12, weight: .medium)
        clearGlyph.setAccessibilityElement(false)
        clearGlyph.cell?.setAccessibilityElement(false)
        solidGlyph.image = NSImage(systemSymbolName: "square.fill", accessibilityDescription: nil)
        solidGlyph.symbolConfiguration = .init(pointSize: 12, weight: .medium)
        solidGlyph.setAccessibilityElement(false)
        solidGlyph.cell?.setAccessibilityElement(false)

        opacitySlider.cell = opacitySliderCell
        opacitySlider.minValue = LauncherAppearance.minOpacity
        opacitySlider.maxValue = LauncherAppearance.maxOpacity
        opacitySlider.doubleValue = LauncherAppearance.defaultOpacity
        opacitySlider.isContinuous = true
        opacitySlider.target = self
        opacitySlider.action = #selector(changeOpacity)
        opacitySlider.setAccessibilityLabel("Glass opacity")
        opacitySlider.setAccessibilityTitleUIElement(opacityLabel)
        opacitySlider.widthAnchor.constraint(equalToConstant: 146).isActive = true

        opacityValueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        opacityValueLabel.alignment = .right
        opacityValueLabel.widthAnchor.constraint(equalToConstant: 36).isActive = true

        let opacityControls = NSStackView(views: [clearGlyph, opacitySlider, solidGlyph, opacityValueLabel])
        opacityControls.orientation = .horizontal
        opacityControls.alignment = .centerY
        opacityControls.spacing = 8
        let opacityRow = makeCardRow(left: opacityLabel, right: opacityControls)

        let slideLabel = makePrimaryLabel("Selection slide")
        selectionSlideSwitch.target = self
        selectionSlideSwitch.action = #selector(changeSelectionSlide)
        selectionSlideSwitch.setAccessibilityLabel("Selection slide")
        selectionSlideSwitch.setAccessibilityTitleUIElement(slideLabel)
        let slideRow = makeCardRow(left: slideLabel, right: selectionSlideSwitch)

        populateCard(appearanceCard, rows: [themeRow, modeRow, opacityRow, slideRow])

        // 3. Shortcuts card
        let shortcutLabel = makePrimaryLabel("Global shortcut")
        statusMessage.font = .systemFont(ofSize: 11.5, weight: .regular)
        statusMessage.maximumNumberOfLines = 1
        statusMessage.lineBreakMode = .byTruncatingTail
        statusMessage.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusIcon.symbolConfiguration = .init(pointSize: 11.5, weight: .semibold)
        statusIcon.setAccessibilityElement(false)
        statusIcon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            statusIcon.widthAnchor.constraint(equalToConstant: 12),
            statusIcon.heightAnchor.constraint(equalToConstant: 12)
        ])
        let statusRow = NSStackView(views: [statusIcon, statusMessage])
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 5

        let shortcutLeft = NSStackView(views: [shortcutLabel, statusRow])
        shortcutLeft.orientation = .vertical
        shortcutLeft.alignment = .leading
        shortcutLeft.spacing = 4

        shortcutKeysStack.orientation = .horizontal
        shortcutKeysStack.alignment = .centerY
        shortcutKeysStack.spacing = 4

        recordButton.target = self
        recordButton.action = #selector(beginRecording)
        recordButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        recordButton.setAccessibilityLabel("Change global shortcut")
        recordButton.setAccessibilityTitleUIElement(shortcutLabel)

        shortcutKeysStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        let shortcutRight = NSStackView(views: [shortcutKeysStack, recordButton])
        shortcutRight.orientation = .horizontal
        shortcutRight.alignment = .centerY
        shortcutRight.spacing = 8

        let shortcutRow = makeCardRow(left: shortcutLeft, right: shortcutRight)

        let loginLabel = makePrimaryLabel("Open at login")
        loginInfo.font = .systemFont(ofSize: 11.5, weight: .regular)
        let loginTextStack = NSStackView(views: [loginLabel, loginInfo])
        loginTextStack.orientation = .vertical
        loginTextStack.alignment = .leading
        loginTextStack.spacing = 3

        loginSwitch.target = self
        loginSwitch.action = #selector(changeOpenAtLogin)
        loginSwitch.setAccessibilityLabel("Open at login")
        loginSwitch.setAccessibilityTitleUIElement(loginLabel)
        let loginRow = makeCardRow(left: loginTextStack, right: loginSwitch)

        populateCard(shortcutsCard, rows: [shortcutRow, loginRow])

        // 4. Single-row Clipboard History card
        let clipboardLabel = makePrimaryLabel("Save clipboard history")
        clipboardInfo.font = .systemFont(ofSize: 11.5, weight: .regular)
        let clipboardTextStack = NSStackView(views: [clipboardLabel, clipboardInfo])
        clipboardTextStack.orientation = .vertical
        clipboardTextStack.alignment = .leading
        clipboardTextStack.spacing = 3

        clearClipboardButton.target = self
        clearClipboardButton.action = #selector(clearClipboardHistory)
        clearClipboardButton.setAccessibilityLabel("Clear clipboard history")

        clipboardSwitch.target = self
        clipboardSwitch.action = #selector(changeClipboard)
        clipboardSwitch.setAccessibilityLabel("Save clipboard history")
        clipboardSwitch.setAccessibilityTitleUIElement(clipboardLabel)

        exclusionsButton.target = self
        exclusionsButton.action = #selector(showExclusions)
        updateExclusionsTitle()
        let clipboardControls = NSStackView(views: [exclusionsButton, clearClipboardButton, clipboardSwitch])
        clipboardControls.orientation = .horizontal
        clipboardControls.alignment = .centerY
        clipboardControls.spacing = 10

        let clipboardRow = makeCardRow(left: clipboardTextStack, right: clipboardControls)

        let clearOnLockLabel = makePrimaryLabel("Clear on lock")
        clearOnLockInfo.font = .systemFont(ofSize: 11.5, weight: .regular)
        let clearOnLockTextStack = NSStackView(views: [clearOnLockLabel, clearOnLockInfo])
        clearOnLockTextStack.orientation = .vertical
        clearOnLockTextStack.alignment = .leading
        clearOnLockTextStack.spacing = 3
        clearOnLockSwitch.target = self
        clearOnLockSwitch.action = #selector(changeClearOnLock)
        clearOnLockSwitch.setAccessibilityLabel("Clear clipboard history on lock")
        clearOnLockSwitch.setAccessibilityTitleUIElement(clearOnLockLabel)
        populateCard(clipboardCard, rows: [clipboardRow, makeCardRow(left: clearOnLockTextStack, right: clearOnLockSwitch)])

        for heading in [appearanceHeading, shortcutsHeading, clipboardHeading] {
            heading.font = .systemFont(ofSize: 11.5, weight: .semibold)
        }

        let sections = NSStackView(views: [
            heroRow,
            makeSection(heading: appearanceHeading, card: appearanceCard),
            makeSection(heading: shortcutsHeading, card: shortcutsCard),
            makeSection(heading: clipboardHeading, card: clipboardCard)
        ])
        sections.orientation = .vertical
        sections.alignment = .leading
        sections.spacing = 16
        sections.setCustomSpacing(18, after: heroRow)
        sections.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(sections)

        window.acceptsMouseMovedEvents = true
        surface.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
            owner: mascot, userInfo: nil
        ))

        NSLayoutConstraint.activate([
            mascot.widthAnchor.constraint(equalToConstant: 56),
            mascot.heightAnchor.constraint(equalToConstant: 56),
            sections.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 20),
            sections.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -20),
            sections.topAnchor.constraint(equalTo: surface.topAnchor, constant: 42),
            sections.bottomAnchor.constraint(equalTo: surface.bottomAnchor, constant: -20),
            surface.widthAnchor.constraint(equalToConstant: 472)
        ])
        for section in sections.arrangedSubviews.dropFirst() {
            section.widthAnchor.constraint(equalTo: sections.widthAnchor).isActive = true
        }

        applyTheme(currentAppearance)
        window.layoutIfNeeded()
        window.center()
    }

    private func makePrimaryLabel(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 13, weight: .medium)
        primaryLabels.append(field)
        return field
    }

    private func makeSection(heading: NSTextField, card: GlassCardView) -> NSStackView {
        let stack = NSStackView(views: [heading, card])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7
        card.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    private func makeCardRow(left: NSView, right: NSView) -> NSView {
        let row = NSView()
        left.translatesAutoresizingMaskIntoConstraints = false
        right.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(left)
        row.addSubview(right)
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            left.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            left.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
            left.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor),
            right.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            right.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            right.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
            right.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor),
            left.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -12)
        ])
        return row
    }

    private func populateCard(_ card: GlassCardView, rows: [NSView]) {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let divider = HairlineView()
                cardDividers.append(divider)
                stack.addArrangedSubview(divider)
                divider.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12)
        ])
    }

    func show(shortcut: LauncherShortcut, isRegistered: Bool, appearance: LauncherAppearance,
              clipboardShortcutRegistered: Bool) {
        currentAppearance = appearance
        layoutControl.selectedSegment = LauncherLayout.allCases.firstIndex(of: appearance.layout) ?? 0
        opacitySlider.doubleValue = appearance.opacity
        opacityValueLabel.stringValue = "\(Int((appearance.opacity * 100).rounded()))%"
        selectionSlideSwitch.isOn = appearance.animateSelection
        applyTheme(appearance)
        self.shortcut = shortcut
        self.isRegistered = isRegistered
        showCurrentShortcut()
        showOpenAtLoginState()
        showClipboardSettings(shortcutRegistered: clipboardShortcutRegistered)
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        setControlsActive(true)
    }

    func redraw() { applyTheme(currentAppearance) }

    func setWindowOrigin(_ origin: NSPoint) {
        window.setFrameOrigin(origin)
    }

    private func setControlsActive(_ active: Bool) {
        for swatch in swatchButtons { swatch.isWindowActive = active }
        layoutControl.isWindowActive = active
        opacitySliderCell.isWindowActive = active
        opacitySlider.needsDisplay = true
        selectionSlideSwitch.isWindowActive = active
        loginSwitch.isWindowActive = active
        clipboardSwitch.isWindowActive = active
        clearOnLockSwitch.isWindowActive = active
        recordButton.isWindowActive = active
        clearClipboardButton.isWindowActive = active
        exclusionsButton.isWindowActive = active
    }

    @objc private func selectThemeSwatch(_ sender: ThemeSwatchButton) {
        currentAppearance.theme = sender.themeOption
        applyTheme(currentAppearance)
        updateAppearance(currentAppearance)
    }

    @objc private func changeAppearance() {
        let layouts = LauncherLayout.allCases
        guard layouts.indices.contains(layoutControl.selectedSegment) else { return }
        currentAppearance.layout = layouts[layoutControl.selectedSegment]
        applyTheme(currentAppearance)
        updateAppearance(currentAppearance)
    }

    @objc private func changeOpacity() {
        let rounded = (opacitySlider.doubleValue * 100).rounded() / 100
        currentAppearance.opacity = LauncherAppearance.clampOpacity(rounded)
        opacityValueLabel.stringValue = "\(Int((currentAppearance.opacity * 100).rounded()))%"
        surface.opacity = currentAppearance.settingsOpacity
        updateAppearance(currentAppearance)
    }

    @objc private func changeSelectionSlide() {
        currentAppearance.animateSelection = selectionSlideSwitch.isOn
        updateAppearance(currentAppearance)
    }

    @objc private func changeOpenAtLogin() {
        do {
            if loginSwitch.isOn { try loginItem.enable() } else { try loginItem.disable() }
            showOpenAtLoginState()
        } catch {
            showOpenAtLoginState()
            loginInfo.stringValue = "Couldn’t update login item. \(error.localizedDescription)"
        }
    }

    private func showOpenAtLoginState() {
        switch loginItem.status {
        case .enabled:
            loginSwitch.isOn = true
            loginInfo.stringValue = "Psst will open automatically when you sign in."
        case .requiresApproval:
            loginSwitch.isOn = true
            loginInfo.stringValue = "Approve Psst in System Settings → Login Items."
        case .notFound:
            loginSwitch.isOn = false
            loginInfo.stringValue = "Login item is invalid. Turn it on to repair it."
        case .notRegistered:
            loginSwitch.isOn = false
            loginInfo.stringValue = "Launch Psst automatically after restart."
        @unknown default:
            loginSwitch.isOn = false
            loginInfo.stringValue = "Launch Psst automatically after restart."
        }
    }

    @objc private func changeClipboard() {
        clipboard.setEnabled(clipboardSwitch.isOn)
        showClipboardSettings(shortcutRegistered: updateClipboard())
    }

    @objc private func changeClearOnLock() { clipboard.clearsOnLock = clearOnLockSwitch.isOn }

    @objc private func showExclusions() {
        let menu = NSMenu(title: "Clipboard exclusions")
        menu.addItem(withTitle: "Exclude Apps…", action: #selector(chooseExcludedApps), keyEquivalent: "").target = self
        if !clipboard.excludedApps.isEmpty {
            menu.addItem(.separator())
            for (id, name) in clipboard.excludedApps.sorted(by: { $0.value < $1.value }) {
                let item = menu.addItem(withTitle: "Allow \(name)", action: #selector(allowApp(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = id
                item.toolTip = id
            }
        }
        menu.popUp(positioning: nil, at: .zero, in: exclusionsButton)
    }

    @objc private func chooseExcludedApps() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.applicationBundle]
        picker.allowsMultipleSelection = true
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.prompt = "Exclude"
        picker.message = "Skip future copies from these apps. Existing clips stay in history."
        picker.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            for url in picker.urls {
                guard let id = Bundle(url: url)?.bundleIdentifier else {
                    self.clipboardInfo.stringValue = "Couldn’t identify \(url.lastPathComponent)."
                    continue
                }
                self.clipboard.excludedApps[id] = FileManager.default.displayName(atPath: url.path)
            }
            self.updateExclusionsTitle()
        }
    }

    @objc private func allowApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        clipboard.excludedApps.removeValue(forKey: id)
        updateExclusionsTitle()
    }

    private func updateExclusionsTitle() {
        let count = clipboard.excludedApps.count
        exclusionsButton.title = count == 0 ? "Exclude…" : "Excluded (\(count))"
        exclusionsButton.setAccessibilityLabel("Exclude apps from clipboard history, \(count) excluded")
    }

    @objc private func clearClipboardHistory() {
        clipboard.clear()
        clearClipboardButton.isHidden = true
        clipboardInfo.stringValue = "Clipboard history cleared."
    }

    func refreshClipboardState(shortcutRegistered: Bool) {
        guard window.isVisible else { return }
        showClipboardSettings(shortcutRegistered: shortcutRegistered)
    }

    private func showClipboardSettings(shortcutRegistered: Bool) {
        clipboardSwitch.isOn = clipboard.isEnabled
        clearOnLockSwitch.isOn = clipboard.clearsOnLock
        clearClipboardButton.isHidden = clipboard.entries.isEmpty
        clearClipboardButton.isEnabled = !clipboard.entries.isEmpty
        if clipboard.isEnabled {
            let shortcut = LauncherShortcut.clipboard.displayName
            clipboardInfo.stringValue = shortcutRegistered
                ? "50 text clips · \(shortcut) to open"
                : "Search Clipboard History to open"
        } else {
            clipboardInfo.stringValue = "Up to 50 text clips on this Mac."
        }
    }

    private func applyTheme(_ appearance: LauncherAppearance) {
        let theme = appearance.theme
        let palette = theme.palette
        window.appearance = theme.appearance
        surface.theme = theme
        surface.opacity = appearance.settingsOpacity
        mascot.theme = theme
        versionPill.theme = theme

        appTitle.textColor = palette.text
        appSubtitle.textColor = palette.subtext
        for heading in [appearanceHeading, shortcutsHeading, clipboardHeading] {
            heading.textColor = palette.subtext
        }
        for label in primaryLabels {
            label.textColor = palette.text
        }
        for card in [appearanceCard, shortcutsCard, clipboardCard] {
            card.theme = theme
        }
        for divider in cardDividers {
            divider.theme = theme
        }
        for swatch in swatchButtons {
            swatch.activeTheme = theme
            swatch.isChosen = swatch.themeOption == theme
        }
        layoutControl.theme = theme
        selectionSlideSwitch.theme = theme
        loginSwitch.theme = theme
        clipboardSwitch.theme = theme
        clearOnLockSwitch.theme = theme
        recordButton.theme = theme
        clearClipboardButton.theme = theme
        exclusionsButton.theme = theme
        clearGlyph.contentTintColor = palette.muted
        solidGlyph.contentTintColor = palette.subtext
        opacitySliderCell.theme = theme
        let solidForced = DisplayOptions.reduceTransparency() || DisplayOptions.increaseContrast()
        opacitySlider.isEnabled = !solidForced
        opacitySlider.alphaValue = solidForced ? 0.45 : 1.0
        opacityValueLabel.stringValue = solidForced ? "Solid" : "\(Int((appearance.opacity * 100).rounded()))%"
        opacitySlider.needsDisplay = true
        opacityValueLabel.textColor = palette.subtext
        let reduceMotion = DisplayOptions.reduceMotion()
        if reduceMotion { mascot.resetGaze() }
        selectionSlideSwitch.isEnabled = !reduceMotion
        selectionSlideSwitch.alphaValue = reduceMotion ? 0.45 : 1.0
        statusMessage.textColor = palette.subtext
        loginInfo.textColor = palette.subtext
        clipboardInfo.textColor = palette.subtext
        clearOnLockInfo.textColor = palette.subtext
        applyStatusIcon(currentStatusKind)
        rebuildShortcutKeycaps()
    }

    private func rebuildShortcutKeycaps() {
        for view in shortcutKeysStack.arrangedSubviews {
            shortcutKeysStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for part in shortcut.keyParts {
            let chip = KeycapView(part, fontSize: 11.5)
            chip.horizontalPadding = part.count > 1 ? 8 : 6.5
            chip.verticalPadding = 3.5
            chip.theme = currentAppearance.theme
            shortcutKeysStack.addArrangedSubview(chip)
        }
    }

    private func applyStatusIcon(_ kind: StatusKind) {
        currentStatusKind = kind
        let palette = currentAppearance.theme.palette
        switch kind {
        case .active:
            statusIcon.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
            statusIcon.contentTintColor = palette.green
        case .warning:
            statusIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            statusIcon.contentTintColor = .systemOrange
        case .recording:
            statusIcon.image = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: nil)
            statusIcon.contentTintColor = palette.accent
        }
    }

    private func setStatus(_ text: String, kind: StatusKind, tooltip: String? = nil) {
        applyStatusIcon(kind)
        statusMessage.stringValue = text
        statusMessage.toolTip = tooltip ?? text
    }

    @objc private func beginRecording() {
        if monitor != nil {
            stopRecording()
            return
        }
        recordButton.title = "Cancel"
        recordButton.isAccent = true
        recordButton.setAccessibilityLabel("Cancel shortcut recording")
        setStatus("Press a shortcut (Esc to cancel)",
                  kind: .recording,
                  tooltip: "Press any shortcut (e.g. ⌃Space, ⌘Space). Esc to cancel.")
        announce("Press any shortcut, or Escape to cancel.")
        symbolicHotKeyToken = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled))
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.isARepeat { return nil }
            if event.keyCode == UInt16(kVK_Escape) {
                self.stopRecording()
            } else if let candidate = LauncherShortcut(event: event) {
                if candidate.isReservedSystemCommand {
                    let msg = "Reserved for macOS commands. Try another."
                    self.setStatus(msg, kind: .warning)
                    self.announce(msg)
                } else if self.clipboard.isEnabled, candidate.conflicts(with: .clipboard) {
                    let msg = "Used by Clipboard History. Try another."
                    self.setStatus(msg, kind: .warning)
                    self.announce(msg)
                } else {
                    if let token = self.symbolicHotKeyToken {
                        PopSymbolicHotKeyMode(token)
                        self.symbolicHotKeyToken = nil
                    }
                    if self.update(candidate) {
                        self.shortcut = candidate
                        self.isRegistered = true
                        self.stopRecording()
                        self.showClipboardSettings(shortcutRegistered: self.updateClipboard())
                    } else {
                        self.symbolicHotKeyToken = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled))
                        let msg = "That shortcut is unavailable. Try another."
                        self.setStatus(msg, kind: .warning)
                        self.announce(msg)
                    }
                }
            } else {
                let msg = "Include Control, Option, or Command."
                self.setStatus(msg, kind: .warning)
                self.announce(msg)
            }
            return nil
        }
    }

    private func announce(_ message: String) {
        NSAccessibility.post(
            element: window,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    private func stopRecording() {
        if let token = symbolicHotKeyToken {
            PopSymbolicHotKeyMode(token)
            symbolicHotKeyToken = nil
        }
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        recordButton.title = "Change…"
        recordButton.isAccent = false
        recordButton.setAccessibilityLabel("Change global shortcut")
        statusMessage.toolTip = nil
        showCurrentShortcut()
    }

    deinit {
        if let token = symbolicHotKeyToken {
            PopSymbolicHotKeyMode(token)
        }
    }

    private func showCurrentShortcut() {
        rebuildShortcutKeycaps()
        setStatus(isRegistered ? "Active across all apps" : "Shortcut unavailable. Choose another.",
                  kind: isRegistered ? .active : .warning)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        setControlsActive(true)
    }

    func windowDidResignKey(_ notification: Notification) {
        setControlsActive(false)
        stopRecording()
        mascot.resetGaze()
    }
    func windowWillClose(_ notification: Notification) {
        stopRecording()
        onClose?()
    }
}

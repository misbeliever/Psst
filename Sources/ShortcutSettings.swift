import AppKit
import Carbon.HIToolbox
import ServiceManagement

struct LauncherShortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let key: String

    static let standard = LauncherShortcut(keyCode: UInt32(kVK_Space),
                                           modifiers: UInt32(controlKey | optionKey), key: "Space")
    static let clipboard = LauncherShortcut(keyCode: UInt32(kVK_ANSI_V),
                                            modifiers: UInt32(controlKey | optionKey), key: "V")

    var displayName: String {
        keyParts.joined()
    }

    var keyParts: [String] {
        let mods = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }
            .map(\.1)
        return mods + [key]
    }

    func conflicts(with other: LauncherShortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.intersection([.control, .option, .command]).isEmpty else { return nil }
        let modifiers = [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey),
                         (.shift, shiftKey), (.command, cmdKey)]
            .reduce(0) { $1.0.intersection(flags).isEmpty ? $0 : $0 | $1.1 }
        let specialKeys = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
                           kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                           kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9,
                            kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17,
                            kVK_F18, kVK_F19, kVK_F20]
        let code = Int(event.keyCode)
        let function = functionKeys.firstIndex(of: code).map { "F\($0 + 1)" }
        let characters = event.characters(byApplyingModifiers: []) ?? ""
        let key = specialKeys[code] ?? function ?? characters.uppercased()
        guard !key.isEmpty, !key.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .privateUse
        }) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), key: key)
    }
}

private final class ThemeSwatchButton: SettingsButton {
    let themeOption: LauncherTheme
    var activeTheme: LauncherTheme = .system { didSet { updateCaption(); needsDisplay = true } }
    var isWindowActive = true { didSet { if oldValue != isWindowActive { needsDisplay = true } } }
    var isChosen: Bool {
        get { state == .on }
        set {
            state = newValue ? .on : .off
            updateCaption()
        }
    }
    private var hovered = false { didSet { needsDisplay = true } }
    private let caption = NSTextField(labelWithString: "")

    // The swatch artwork is drawn from the bottom edge.
    override var isFlipped: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, isEnabled, let superview else { return nil }
        return bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        var inside = true
        if let window {
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                inside = bounds.contains(convert(next.locationInWindow, from: nil))
                if next.type == .leftMouseUp { break }
            }
        }
        if inside, let action {
            sendAction(action, to: target)
        }
    }

    init(theme: LauncherTheme) {
        self.themeOption = theme
        super.init(frame: .zero)
        setButtonType(.radio)
        title = theme.title
        focusRingType = .exterior
        caption.stringValue = theme.title
        caption.font = .systemFont(ofSize: 10.5, weight: .medium)
        caption.alignment = .center
        caption.translatesAutoresizingMaskIntoConstraints = false
        caption.setAccessibilityElement(false)
        addSubview(caption)
        setAccessibilityElement(true)
        setAccessibilityLabel("\(theme.title) theme")
        setAccessibilityRole(.radioButton)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 50),
            heightAnchor.constraint(equalToConstant: 46),
            caption.centerXAnchor.constraint(equalTo: centerXAnchor),
            caption.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        updateCaption()
    }

    required init?(coder: NSCoder) { nil }

    private func updateCaption() {
        let palette = activeTheme.palette
        caption.textColor = isChosen ? palette.text : palette.muted
        caption.font = .systemFont(ofSize: 10.5, weight: isChosen ? .semibold : .medium)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        let swatchRect = NSRect(x: 5, y: 18, width: 40, height: 25)
        let path = NSBezierPath(roundedRect: swatchRect, xRadius: 7, yRadius: 7)

        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        if themeOption == .system {
            NSColor(srgbRed: 0.94, green: 0.95, blue: 0.97, alpha: 1).setFill()
            swatchRect.fill()
            let darkHalf = NSBezierPath()
            darkHalf.move(to: NSPoint(x: swatchRect.maxX, y: swatchRect.maxY))
            darkHalf.line(to: NSPoint(x: swatchRect.maxX, y: swatchRect.minY))
            darkHalf.line(to: NSPoint(x: swatchRect.minX, y: swatchRect.minY))
            darkHalf.close()
            NSColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 1).setFill()
            darkHalf.fill()
        } else {
            let p = themeOption.palette
            p.base.setFill()
            swatchRect.fill()
            let band = NSRect(x: swatchRect.minX, y: swatchRect.minY,
                              width: swatchRect.width, height: swatchRect.height * 0.36)
            p.surface0.withAlphaComponent(0.55).setFill()
            band.fill()
            p.accent.setFill()
            NSBezierPath(ovalIn: NSRect(x: swatchRect.maxX - 9, y: swatchRect.maxY - 9, width: 5, height: 5)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        let activePalette = activeTheme.palette
        let isLight = activeTheme.resolvedIsLight(for: effectiveAppearance)
        let ringColor = activeTheme.accentColor(windowActive: isWindowActive, appearance: effectiveAppearance)
        if isChosen {
            let outer = NSBezierPath(roundedRect: swatchRect.insetBy(dx: -2, dy: -2), xRadius: 8.5, yRadius: 8.5)
            ringColor.withAlphaComponent(isWindowActive ? 0.28 : 0.16).setStroke()
            outer.lineWidth = 3.5
            outer.stroke()

            let ring = NSBezierPath(roundedRect: swatchRect.insetBy(dx: -0.5, dy: -0.5), xRadius: 7.5, yRadius: 7.5)
            ringColor.setStroke()
            ring.lineWidth = 1.8
            ring.stroke()
        } else {
            let border = NSBezierPath(roundedRect: swatchRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6.5, yRadius: 6.5)
            let strokeColor: NSColor = isLight
                ? activePalette.border.withAlphaComponent(hovered ? 0.72 : 0.45)
                : NSColor.white.withAlphaComponent(hovered ? 0.34 : 0.16)
            strokeColor.setStroke()
            border.lineWidth = 1
            border.stroke()
        }
    }
}

private final class VersionPillView: NSView {
    private let label = NSTextField(labelWithString: "")
    var theme: LauncherTheme = .system { didSet { updateStyle() } }

    init(_ version: String) {
        super.init(frame: .zero)
        label.stringValue = version
        label.font = .monospacedSystemFont(ofSize: 10.5, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            trailingAnchor.constraint(equalTo: label.trailingAnchor, constant: 7),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: 2)
        ])
        updateStyle()
    }

    required init?(coder: NSCoder) { nil }

    private func updateStyle() {
        label.textColor = theme.palette.muted
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        let fill: NSColor = isLight
            ? theme.palette.surface0.withAlphaComponent(0.6)
            : NSColor.white.withAlphaComponent(0.08)
        let stroke: NSColor = isLight
            ? theme.palette.border.withAlphaComponent(0.4)
            : NSColor.white.withAlphaComponent(0.14)
        fill.setFill()
        path.fill()
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

private final class AccentSliderCell: NSSliderCell {
    var theme: LauncherTheme = .system
    var isWindowActive = true

    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let palette = theme.palette
        let effective = controlView?.effectiveAppearance ?? .currentDrawing()
        let isLight = theme.resolvedIsLight(for: effective)
        let barHeight: CGFloat = 4.5
        let barRect = NSRect(x: rect.minX, y: rect.midY - barHeight / 2, width: rect.width, height: barHeight)
        let trackPath = NSBezierPath(roundedRect: barRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        let trackColor: NSColor = isLight
            ? palette.surface1.withAlphaComponent(0.75)
            : NSColor.white.withAlphaComponent(0.14)
        trackColor.setFill()
        trackPath.fill()

        let range = max(maxValue - minValue, 0.0001)
        let fraction = CGFloat(min(1, max(0, (doubleValue - minValue) / range)))
        let fillWidth = max(barHeight, barRect.width * fraction)
        let fillRect = NSRect(x: barRect.minX, y: barRect.minY, width: fillWidth, height: barHeight)
        let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        theme.accentColor(windowActive: isWindowActive, appearance: effective).setFill()
        fillPath.fill()
    }

    override func drawKnob(_ knobRect: NSRect) {
        let side: CGFloat = 14
        let circle = NSRect(x: knobRect.midX - side / 2, y: knobRect.midY - side / 2, width: side, height: side)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: circle).fill()
        NSGraphicsContext.restoreGraphicsState()

        NSColor.black.withAlphaComponent(0.12).setStroke()
        let border = NSBezierPath(ovalIn: circle.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 0.75
        border.stroke()
    }
}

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
    private let opacitySlider = NSSlider(value: LauncherAppearance.defaultOpacity,
                                         minValue: LauncherAppearance.minOpacity,
                                         maxValue: LauncherAppearance.maxOpacity,
                                         target: nil, action: nil)
    private let clearGlyph = NSImageView()
    private let solidGlyph = NSImageView()
    private let opacityValueLabel = NSTextField(labelWithString: "55%")
    private let selectionSlideSwitch = ThemeSwitch()

    private let shortcutKeysStack = NSStackView()
    private let recordButton = NSButton(title: "Change…", target: nil, action: nil)
    private let statusDot = RunningDotView()
    private let statusMessage = NSTextField(wrappingLabelWithString: "")

    private let loginSwitch = ThemeSwitch()
    private let loginInfo = NSTextField(wrappingLabelWithString: "Launch Psst automatically after restart.")

    private let clipboardSwitch = ThemeSwitch()
    private let clipboardInfo = NSTextField(wrappingLabelWithString: "")
    private let clearClipboardButton = NSButton(title: "Clear", target: nil, action: nil)

    private let update: (LauncherShortcut) -> Bool
    private let updateAppearance: (LauncherAppearance) -> Void
    private let clipboard: ClipboardHistory
    private let updateClipboard: () -> Bool
    var onClose: (() -> Void)?
    var isVisible: Bool { window.isVisible }
    var windowFrame: NSRect { window.frame }
    var windowScreen: NSScreen? { window.screen }

    private var monitor: Any?
    private var shortcut = LauncherShortcut.standard
    private var isRegistered = false
    private var currentAppearance = LauncherAppearance(defaults: .standard)

    init(update: @escaping (LauncherShortcut) -> Bool, updateAppearance: @escaping (LauncherAppearance) -> Void,
         clipboard: ClipboardHistory, updateClipboard: @escaping () -> Bool) {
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
        for swatch in swatchButtons {
            swatch.target = self
            swatch.action = #selector(selectThemeSwatch(_:))
        }
        let swatchStack = NSStackView(views: swatchButtons)
        swatchStack.orientation = .horizontal
        swatchStack.alignment = .centerY
        swatchStack.spacing = 6
        let themeRow = makeCardRow(left: themeLabel, right: swatchStack)

        let modeLabel = makePrimaryLabel("Window mode")
        layoutControl.target = self
        layoutControl.action = #selector(changeAppearance)
        layoutControl.setAccessibilityLabel("Window mode")
        let modeRow = makeCardRow(left: modeLabel, right: layoutControl)

        let opacityLabel = makePrimaryLabel("Glass opacity")
        clearGlyph.image = NSImage(systemSymbolName: "square.dashed", accessibilityDescription: "Clear glass")
        clearGlyph.symbolConfiguration = .init(pointSize: 12, weight: .medium)
        solidGlyph.image = NSImage(systemSymbolName: "square.fill", accessibilityDescription: "Solid surface")
        solidGlyph.symbolConfiguration = .init(pointSize: 12, weight: .medium)

        opacitySlider.cell = opacitySliderCell
        opacitySlider.minValue = LauncherAppearance.minOpacity
        opacitySlider.maxValue = LauncherAppearance.maxOpacity
        opacitySlider.doubleValue = LauncherAppearance.defaultOpacity
        opacitySlider.isContinuous = true
        opacitySlider.target = self
        opacitySlider.action = #selector(changeOpacity)
        opacitySlider.setAccessibilityLabel("Glass opacity")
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
        let slideRow = makeCardRow(left: slideLabel, right: selectionSlideSwitch)

        populateCard(appearanceCard, rows: [themeRow, modeRow, opacityRow, slideRow])

        // 3. Shortcuts card
        let shortcutLabel = makePrimaryLabel("Global shortcut")
        statusMessage.font = .systemFont(ofSize: 11.5, weight: .regular)
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        let statusRow = NSStackView(views: [statusDot, statusMessage])
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 6

        let shortcutLeft = NSStackView(views: [shortcutLabel, statusRow])
        shortcutLeft.orientation = .vertical
        shortcutLeft.alignment = .leading
        shortcutLeft.spacing = 4

        shortcutKeysStack.orientation = .horizontal
        shortcutKeysStack.alignment = .centerY
        shortcutKeysStack.spacing = 4

        recordButton.target = self
        recordButton.action = #selector(beginRecording)
        recordButton.bezelStyle = .rounded
        recordButton.setAccessibilityLabel("Change global shortcut")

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
        clearClipboardButton.bezelStyle = .rounded
        clearClipboardButton.controlSize = .small
        clearClipboardButton.setAccessibilityLabel("Clear clipboard history")

        clipboardSwitch.target = self
        clipboardSwitch.action = #selector(changeClipboard)
        clipboardSwitch.setAccessibilityLabel("Save clipboard history")

        let clipboardControls = NSStackView(views: [clearClipboardButton, clipboardSwitch])
        clipboardControls.orientation = .horizontal
        clipboardControls.alignment = .centerY
        clipboardControls.spacing = 10

        let clipboardRow = makeCardRow(left: clipboardTextStack, right: clipboardControls)
        populateCard(clipboardCard, rows: [clipboardRow])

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

    private func setControlsActive(_ active: Bool) {
        for swatch in swatchButtons { swatch.isWindowActive = active }
        layoutControl.isWindowActive = active
        opacitySliderCell.isWindowActive = active
        opacitySlider.needsDisplay = true
        selectionSlideSwitch.isWindowActive = active
        loginSwitch.isWindowActive = active
        clipboardSwitch.isWindowActive = active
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
        let wantsEnabled = loginSwitch.isOn
        let service = SMAppService.mainApp
        do {
            if wantsEnabled {
                try service.register()
            } else {
                try service.unregister()
            }
            showOpenAtLoginState()
        } catch {
            showOpenAtLoginState()
            loginInfo.stringValue = "Couldn’t update login item. Move Psst to Applications and try again."
        }
    }

    private func showOpenAtLoginState() {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            loginSwitch.isOn = true
            loginInfo.stringValue = "Psst will open automatically when you sign in."
        case .requiresApproval:
            loginSwitch.isOn = true
            loginInfo.stringValue = "Approve Psst in System Settings → Login Items."
        case .notRegistered, .notFound:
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
        clearClipboardButton.isHidden = clipboard.entries.isEmpty
        clearClipboardButton.isEnabled = !clipboard.entries.isEmpty
        if clipboard.isEnabled {
            let shortcut = LauncherShortcut.clipboard.displayName
            clipboardInfo.stringValue = shortcutRegistered
                ? "Up to 50 plain-text clips · \(shortcut) to open"
                : "Up to 50 plain-text clips · Search Clipboard History"
        } else {
            clipboardInfo.stringValue = "Up to 50 plain-text clips on this Mac."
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
        clearGlyph.contentTintColor = palette.muted
        solidGlyph.contentTintColor = palette.subtext
        opacitySliderCell.theme = theme
        opacitySlider.needsDisplay = true
        opacityValueLabel.textColor = palette.subtext
        statusMessage.textColor = palette.subtext
        loginInfo.textColor = palette.subtext
        clipboardInfo.textColor = palette.subtext
        statusDot.color = isRegistered ? palette.green : .systemOrange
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

    @objc private func beginRecording() {
        if monitor != nil {
            stopRecording()
            return
        }
        recordButton.title = "Cancel"
        statusDot.color = currentAppearance.theme.palette.accent
        statusMessage.stringValue = "Press a key with ⌃, ⌥, or ⌘. Esc to cancel."
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.isARepeat { return nil }
            if event.keyCode == UInt16(kVK_Escape) {
                self.stopRecording()
            } else if let candidate = LauncherShortcut(event: event) {
                if self.clipboard.isEnabled, candidate.conflicts(with: .clipboard) {
                    self.statusDot.color = .systemOrange
                    self.statusMessage.stringValue = "Used by Clipboard History. Try another."
                } else if self.update(candidate) {
                    self.shortcut = candidate
                    self.isRegistered = true
                    self.stopRecording()
                    self.showClipboardSettings(shortcutRegistered: self.updateClipboard())
                } else {
                    self.statusDot.color = .systemOrange
                    self.statusMessage.stringValue = "That shortcut is unavailable. Try another."
                }
            } else {
                self.statusDot.color = .systemOrange
                self.statusMessage.stringValue = "Include Control, Option, or Command."
            }
            return nil
        }
    }

    private func stopRecording() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        recordButton.title = "Change…"
        showCurrentShortcut()
    }

    private func showCurrentShortcut() {
        rebuildShortcutKeycaps()
        statusDot.color = isRegistered ? currentAppearance.theme.palette.green : .systemOrange
        statusMessage.stringValue = isRegistered
            ? "Active across all apps"
            : "Shortcut unavailable. Choose another."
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

import AppKit
import Carbon.HIToolbox

struct LauncherShortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let key: String

    static let standard = LauncherShortcut(keyCode: UInt32(kVK_Space),
                                           modifiers: UInt32(controlKey | optionKey), key: "Space")
    static let clipboard = LauncherShortcut(keyCode: UInt32(kVK_ANSI_V),
                                            modifiers: UInt32(controlKey | optionKey), key: "V")

    var displayName: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }
            .map(\.1).joined() + key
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

final class ShortcutSettings: NSObject, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 430, height: 400),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let button = NSButton(title: "Change…", target: nil, action: nil)
    private let value = NSTextField(labelWithString: "")
    private let message = NSTextField(wrappingLabelWithString: "")
    private let themePicker = NSPopUpButton()
    private let layoutPicker = NSPopUpButton()
    private let mascot = MidnightPeek()
    private let update: (LauncherShortcut) -> Bool
    private let updateAppearance: (LauncherAppearance) -> Void
    private let clipboard: ClipboardHistory
    private let updateClipboard: () -> Bool
    private let clipboardToggle = NSButton(checkboxWithTitle: "Save clipboard history", target: nil, action: nil)
    private let clipboardInfo = NSTextField(wrappingLabelWithString: "")
    private let clearClipboardButton = NSButton(title: "Clear History", target: nil, action: nil)
    private var monitor: Any?
    private var shortcut = LauncherShortcut.standard
    private var isRegistered = false

    init(update: @escaping (LauncherShortcut) -> Bool, updateAppearance: @escaping (LauncherAppearance) -> Void,
         clipboard: ClipboardHistory, updateClipboard: @escaping () -> Bool) {
        self.update = update
        self.updateAppearance = updateAppearance
        self.clipboard = clipboard
        self.updateClipboard = updateClipboard
        super.init()
        window.title = "Psst Settings"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.center()

        let title = NSTextField(labelWithString: "Global shortcut")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        value.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
        value.setAccessibilityLabel("Current global shortcut")
        button.target = self
        button.action = #selector(beginRecording)
        button.bezelStyle = .rounded
        button.setAccessibilityLabel("Change global shortcut")
        let row = NSStackView(views: [title, value, button])
        row.spacing = 12
        row.alignment = .centerY

        message.textColor = .secondaryLabelColor
        themePicker.addItems(withTitles: LauncherTheme.allCases.map(\.title))
        layoutPicker.addItems(withTitles: LauncherLayout.allCases.map(\.title))
        themePicker.setAccessibilityLabel("Theme")
        layoutPicker.setAccessibilityLabel("Window mode")
        for picker in [themePicker, layoutPicker] {
            picker.target = self
            picker.action = #selector(changeAppearance)
            picker.widthAnchor.constraint(greaterThanOrEqualToConstant: 134).isActive = true
        }
        let appearanceGrid = NSGridView(views: [
            [NSTextField(labelWithString: "Theme"), themePicker],
            [NSTextField(labelWithString: "Window mode"), layoutPicker]
        ])
        appearanceGrid.rowSpacing = 10
        appearanceGrid.columnSpacing = 16
        appearanceGrid.column(at: 0).xPlacement = .leading
        appearanceGrid.column(at: 1).xPlacement = .leading

        let divider = NSBox()
        divider.boxType = .separator
        clipboardToggle.target = self
        clipboardToggle.action = #selector(changeClipboard)
        clearClipboardButton.target = self
        clearClipboardButton.action = #selector(clearClipboardHistory)
        clearClipboardButton.bezelStyle = .rounded
        let clipboardRow = NSStackView(views: [clipboardToggle, clearClipboardButton])
        clipboardRow.spacing = 12
        clipboardRow.alignment = .centerY
        mascot.setAccessibilityElement(false)
        let stack = NSStackView(views: [mascot, appearanceGrid, divider, row, message, clipboardRow, clipboardInfo])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = window.contentView!
        content.addSubview(stack)
        window.acceptsMouseMovedEvents = true
        content.addTrackingArea(NSTrackingArea(rect: .zero,
                                               options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited],
                                               owner: mascot, userInfo: nil))
        NSLayoutConstraint.activate([
            mascot.widthAnchor.constraint(equalToConstant: 60),
            mascot.heightAnchor.constraint(equalToConstant: 60),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 25),
            divider.widthAnchor.constraint(equalTo: stack.widthAnchor),
            message.widthAnchor.constraint(equalTo: stack.widthAnchor),
            clipboardInfo.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    func show(shortcut: LauncherShortcut, isRegistered: Bool, appearance: LauncherAppearance,
              clipboardShortcutRegistered: Bool) {
        themePicker.selectItem(at: LauncherTheme.allCases.firstIndex(of: appearance.theme) ?? 0)
        layoutPicker.selectItem(at: LauncherLayout.allCases.firstIndex(of: appearance.layout) ?? 0)
        applyTheme(appearance.theme)
        self.shortcut = shortcut
        self.isRegistered = isRegistered
        showCurrentShortcut()
        showClipboardSettings(shortcutRegistered: clipboardShortcutRegistered)
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    @objc private func changeClipboard() {
        clipboard.setEnabled(clipboardToggle.state == .on)
        showClipboardSettings(shortcutRegistered: updateClipboard())
    }

    @objc private func clearClipboardHistory() {
        clipboard.clear()
        clearClipboardButton.isEnabled = false
        clipboardInfo.stringValue = "Clipboard history cleared."
    }

    func refreshClipboardState(shortcutRegistered: Bool) {
        guard window.isVisible else { return }
        showClipboardSettings(shortcutRegistered: shortcutRegistered)
    }

    private func showClipboardSettings(shortcutRegistered: Bool) {
        clipboardToggle.state = clipboard.isEnabled ? .on : .off
        clearClipboardButton.isEnabled = !clipboard.entries.isEmpty
        let storage = "Keeps up to 50 distinct plain-text clips on this Mac."
        if clipboard.isEnabled {
            let shortcut = LauncherShortcut.clipboard.displayName
            let access = shortcutRegistered ? "\(shortcut) opens history." : "\(shortcut) is unavailable. Search for Clipboard History in Psst."
            clipboardInfo.stringValue = "\(storage) \(access)"
        } else {
            clipboardInfo.stringValue = storage
        }
    }

    @objc private func changeAppearance() {
        let themes = LauncherTheme.allCases
        let layouts = LauncherLayout.allCases
        guard themes.indices.contains(themePicker.indexOfSelectedItem),
              layouts.indices.contains(layoutPicker.indexOfSelectedItem) else { return }
        let appearance = LauncherAppearance(theme: themes[themePicker.indexOfSelectedItem],
                                            layout: layouts[layoutPicker.indexOfSelectedItem])
        applyTheme(appearance.theme)
        updateAppearance(appearance)
    }

    private func applyTheme(_ theme: LauncherTheme) {
        window.appearance = theme.appearance
        window.backgroundColor = theme.colors.base
        mascot.theme = theme
        message.textColor = theme.colors.secondary
        clipboardInfo.textColor = theme.colors.secondary
    }

    @objc private func beginRecording() {
        guard monitor == nil else { return }
        button.title = "Recording…"
        message.stringValue = "Press a key with Control, Option, or Command. Press Escape to cancel."
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.isARepeat { return nil }
            if event.keyCode == UInt16(kVK_Escape) {
                self.stopRecording()
            } else if let candidate = LauncherShortcut(event: event) {
                if self.clipboard.isEnabled, candidate.conflicts(with: .clipboard) {
                    self.message.stringValue = "That shortcut is used by Clipboard History. Try another, or press Escape to cancel."
                } else if self.update(candidate) {
                    self.shortcut = candidate
                    self.isRegistered = true
                    self.stopRecording()
                    self.showClipboardSettings(shortcutRegistered: self.updateClipboard())
                } else {
                    self.message.stringValue = "That shortcut is unavailable. Try another, or press Escape to cancel."
                }
            } else {
                self.message.stringValue = "Include Control, Option, or Command and try again."
            }
            return nil
        }
    }

    private func stopRecording() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        button.title = "Change…"
        showCurrentShortcut()
    }

    private func showCurrentShortcut() {
        value.stringValue = shortcut.displayName
        message.stringValue = isRegistered
            ? "Use this shortcut from any app to open Psst."
            : "This shortcut is unavailable. Choose a different combination."
    }

    func windowDidResignKey(_ notification: Notification) {
        stopRecording()
        mascot.resetGaze()
    }
    func windowWillClose(_ notification: Notification) { stopRecording() }
}

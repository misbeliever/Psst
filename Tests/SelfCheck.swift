import AppKit
import Carbon.HIToolbox

private func checkHomebrewUpgrade() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let opt = root.appendingPathComponent("opt/psst")
    try files.createDirectory(at: opt.deletingLastPathComponent(), withIntermediateDirectories: true)
    precondition(HomebrewInstallation(app: root.appendingPathComponent("Applications/Psst.app"), home: root) == nil)
    var monitor: DispatchSourceFileSystemObject?
    defer { monitor?.cancel() }
    var replacements: [String] = []
    var original: HomebrewInstallation?
    for version in ["0.1.0", "0.1.1", "0.1.2"] {
        let keg = root.appendingPathComponent("Cellar/psst/\(version)")
        let app = keg.appendingPathComponent("libexec/Psst.app")
        let executable = app.appendingPathComponent("Contents/MacOS/Psst")
        try files.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(at: executable, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        try files.createSymbolicLink(at: opt, withDestinationURL: keg)
        let item = HomebrewInstallation(app: app, home: root)!
        if version == "0.1.0" {
            original = item
            try item.enable()
            try Data("invalid plist".utf8).write(to: item.plist)
            precondition(item.status == .notFound)
            try item.enable()
            monitor = item.watchUpgrades { replacements.append($0.path) }
            precondition(monitor != nil)
        }
        let data = try Data(contentsOf: item.plist)
        let job = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        let args = job["ProgramArguments"] as! [String]
        precondition(job["RunAtLoad"] as? Bool == true && args.first == "/usr/bin/open")
        precondition(URL(fileURLWithPath: args.last!).resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path)
        precondition(item.status == .enabled)
        if version != "0.1.0" {
            let expected = version == "0.1.1" ? 1 : 2
            let deadline = Date().addingTimeInterval(2)
            while replacements.count < expected && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            precondition(replacements.count == expected && replacements.last == app.resolvingSymlinksInPath().path)
        }
        if version == "0.1.1" {
            // Re-arm the old instance after a failed launch, then update an unrelated formula.
            monitor?.cancel()
            monitor = original!.watchUpgrades { replacements.append($0.path) }
            try Data().write(to: root.appendingPathComponent("opt/unrelated"))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            precondition(replacements.count == 1)
        } else if version == "0.1.2" {
            try files.removeItem(at: executable)
            precondition(item.status == .notFound)
            try item.disable()
            precondition(!files.fileExists(atPath: item.plist.path))
        }
        try files.removeItem(at: opt)
        try files.removeItem(at: keg)
    }
}

private final class SettingsActionProbe: NSObject {
    private(set) var count = 0
    @objc func activate(_ sender: NSControl) { count += 1 }
}

private func checkSettingsActivation() {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let probe = SettingsActionProbe()
    let toggle = ThemeSwitch()
    let layout = ThemeSegmentedControl(labels: LauncherLayout.allCases.map(\.title))
    for control in [toggle, layout] as [NSControl] {
        window.contentView?.addSubview(control)
        control.target = probe
        control.action = #selector(SettingsActionProbe.activate(_:))
        precondition(control.acceptsFirstResponder)
    }

    func key(_ characters: String, code: Int, repeatKey: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: repeatKey, keyCode: UInt16(code))!
    }
    toggle.keyDown(with: key(" ", code: kVK_Space))
    toggle.keyDown(with: key(" ", code: kVK_Space, repeatKey: true))
    precondition(toggle.isOn && probe.count == 1)
    precondition(toggle.accessibilityPerformPress() && !toggle.isOn && probe.count == 2)
    toggle.isEnabled = false
    toggle.keyDown(with: key(" ", code: kVK_Space))
    precondition(!toggle.accessibilityPerformPress() && !toggle.isOn && probe.count == 2)

    layout.selectedSegment = 0
    let rightArrow = key(String(UnicodeScalar(NSRightArrowFunctionKey)!), code: kVK_RightArrow)
    layout.keyDown(with: rightArrow)
    layout.keyDown(with: rightArrow)
    precondition(layout.selectedSegment == 1 && probe.count == 3)
}

private func checkApplicationRefreshSelection() {
    _ = NSApplication.shared
    let launcher = Launcher()
    launcher.configurePanel()
    launcher.history = LauncherHistory()
    let terminal = Application(name: "Terminal", url: URL(fileURLWithPath: "/Terminal.app"))
    let editor = Application(name: "Terminal Editor", url: URL(fileURLWithPath: "/Terminal Editor.app"))
    let exactMatch = Application(name: "Term", url: URL(fileURLWithPath: "/Term.app"))
    let renamedTerminal = Application(name: "My Terminal", url: terminal.url)

    launcher.applications = [editor, terminal]
    launcher.search.stringValue = "term"
    launcher.updateResults()
    launcher.table.selectRowIndexes(IndexSet(integer: launcher.results.firstIndex(of: .application(terminal))!),
                                    byExtendingSelection: false)
    launcher.applyApplicationRefresh([exactMatch, editor, renamedTerminal])
    precondition(launcher.table.selectedRow == launcher.results.firstIndex(of: .application(renamedTerminal)),
                 "App refresh must preserve the selected app even if it moves or its display name changes")

    launcher.search.stringValue = "terminal"
    launcher.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: launcher.search))
    precondition(launcher.table.selectedRow == 0 && launcher.results.first == .application(editor))

    launcher.table.selectRowIndexes(IndexSet(integer: launcher.results.firstIndex(of: .application(renamedTerminal))!),
                                    byExtendingSelection: false)
    launcher.applyApplicationRefresh([exactMatch, editor])
    precondition(launcher.table.selectedRow == 0 && launcher.results.first == .application(editor))
}


private func checkLauncherInput() {
    _ = NSApplication.shared
    let launcher = Launcher()
    launcher.configurePanel()
    let app = Application(name: "Terminal", url: URL(fileURLWithPath: "/Terminal.app"))
    let oldLaunch = UUID()
    launcher.pendingLaunchID = oldLaunch
    launcher.prepareForPresentation(clipboardMode: false)
    precondition(launcher.pendingLaunchID == nil)
    launcher.search.stringValue = "new search"
    let failure = CocoaError(.fileNoSuchFile)
    launcher.finishLaunch(oldLaunch, app: app, query: "term", error: failure)
    precondition(launcher.search.stringValue == "new search" && launcher.statusMessage.isHidden)
    let newLaunch = UUID()
    launcher.pendingLaunchID = newLaunch
    launcher.finishLaunch(oldLaunch, app: app, query: "term", error: failure)
    precondition(launcher.pendingLaunchID == newLaunch && !launcher.panel.isVisible)

    precondition(launcher.panel.makeFirstResponder(launcher.search))
    let editor = launcher.search.currentEditor() as! NSTextView
    editor.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0),
                         replacementRange: NSRange(location: NSNotFound, length: 0))
    precondition(editor.hasMarkedText())
    for code in [kVK_Return, kVK_ANSI_KeypadEnter] {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: launcher.panel.windowNumber, context: nil, characters: "\r",
                                     charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: UInt16(code))!
        precondition(!launcher.handlePanelKey(event), "Return must reach the input method during composition")
    }
    let newline = #selector(NSResponder.insertNewline(_:))
    precondition(!launcher.control(launcher.search, textView: editor, doCommandBy: newline))
    editor.unmarkText()
    precondition(launcher.control(launcher.search, textView: editor, doCommandBy: newline))
}

private func checkGlobalShortcuts() {
    _ = NSApplication.shared
    let manager = GlobalHotKeyManager()
    defer { manager.unregisterAll() }
    let modifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)
    let first = LauncherShortcut(keyCode: UInt32(kVK_F17), modifiers: modifiers, key: "F17")
    let second = LauncherShortcut(keyCode: UInt32(kVK_F18), modifiers: modifiers, key: "F18")
    precondition(manager.install())
    precondition(manager.registerMain(first))
    precondition(manager.registerClipboard(second))
    precondition(!manager.registerMain(second), "A clipboard conflict must reject the replacement")
    manager.unregisterClipboard()
    precondition(!manager.registerClipboard(first), "A failed replacement must keep the original binding")
    precondition(manager.registerMain(second))
    precondition(manager.registerClipboard(first), "Replacing the main shortcut must release its old binding")
    manager.unregisterAll()
    precondition(!manager.isMainRegistered && !manager.isClipboardRegistered)
    precondition(manager.install() && manager.registerMain(first) && manager.registerClipboard(second))

    let initialMode = GetSymbolicHotKeyMode()
    var attempts: [LauncherShortcut] = []
    let settings = ShortcutSettings(update: { shortcut in
        attempts.append(shortcut)
        return manager.registerMain(shortcut)
    }, updateAppearance: { _ in }, clipboard: ClipboardHistory(), updateClipboard: { true })
    defer { withExtendedLifetime(settings) {} }
    let button = settings.recordButton
    let window = button.window!
    func startRecording() {
        button.performClick(nil)
        precondition(GetSymbolicHotKeyMode() == OptionBits(kHIHotKeyModeAllDisabled))
    }
    func sendKey(_ code: Int, flags: NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                     windowNumber: window.windowNumber, context: nil, characters: "",
                                     charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code))!
        NSApp.sendEvent(event)
    }

    startRecording()
    sendKey(kVK_Escape)
    precondition(attempts.isEmpty && GetSymbolicHotKeyMode() == initialMode)
    startRecording()
    settings.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: window))
    precondition(GetSymbolicHotKeyMode() == initialMode)
    startRecording()
    let flags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    sendKey(kVK_F18, flags: flags)
    precondition(attempts == [second] && GetSymbolicHotKeyMode() == OptionBits(kHIHotKeyModeAllDisabled))
    manager.unregisterClipboard()
    sendKey(kVK_F18, flags: flags)
    precondition(attempts == [second, second] && GetSymbolicHotKeyMode() == initialMode)
    precondition(!manager.registerClipboard(second))
    precondition(manager.registerClipboard(first))
    startRecording()
    window.close()
    precondition(GetSymbolicHotKeyMode() == initialMode)
}

@main
enum PsstChecks {
    static func main() throws {
        if CommandLine.arguments.contains("--shortcut-self-check") {
            checkGlobalShortcuts()
            print("Global shortcut registration, conflicts, replacement, and recorder cleanup passed")
        } else if CommandLine.arguments.contains("--clipboard-self-check") {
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
        } else if CommandLine.arguments.contains("--benchmark-search") {
            let installed = Application.installed()
            var apps = installed
            var suffix = 1
            while apps.count < 200 {
                let base = installed.isEmpty ? Application(name: "Sample App", url: URL(fileURLWithPath: "/Applications/Sample.app"))
                    : installed[suffix % installed.count]
                apps.append(Application(name: "\(base.name) \(suffix)", url: URL(fileURLWithPath: "/Applications/App\(suffix).app")))
                suffix += 1
            }
            let queries = ["", "s", "ss", "am", "sett", "trml", "displays", "dark mode", "xcode", "zzzzz"]
            var history = LauncherHistory()
            for app in apps.prefix(10) { history.record(app, for: "s") }
            // Warm up
            for query in queries { _ = LauncherResult.search(query, applications: apps, history: history) }
            var samples: [Double] = []
            let trials = 50
            for _ in 0..<trials {
                for query in queries {
                    let start = CFAbsoluteTimeGetCurrent()
                    _ = LauncherResult.search(query, applications: apps, history: history)
                    samples.append((CFAbsoluteTimeGetCurrent() - start) * 1_000)
                }
            }
            samples.sort()
            let median = samples[samples.count / 2]
            let p95 = samples[Int(Double(samples.count - 1) * 0.95)]
            let maxMs = samples.last ?? 0
            print(String(format: "search_200_apps_ms median=%.3f p95=%.3f max=%.3f (n=%d, apps=%d)",
                         median, p95, maxMs, samples.count, apps.count))
            precondition(p95 < 1.0, String(format: "200-app filter p95 %.3f ms exceeded 1.0 ms budget", p95))
        } else if CommandLine.arguments.contains("--settings-self-check") {
            try checkHomebrewUpgrade()
            checkSettingsActivation()
            print("Settings keyboard and accessibility activation checks passed")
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
            let activityMonitor = Application(name: "Activity Monitor", url: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            let swiftTerm = Application(name: "SwiftTerm", url: URL(fileURLWithPath: "/SwiftTerm.app"))
            let onePassword = Application(name: "1Password", url: URL(fileURLWithPath: "/1Password.app"))
            let terminal = Application(name: "Terminal", url: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
            precondition(LauncherResult.search("sett", applications: [systemSettings]).map(\.name)
                         == ["System Settings", "Psst Settings"])
            precondition(Array(LauncherResult.search("ss", applications: [systemSettings]).prefix(2).map(\.name))
                         == ["System Settings", "Psst Settings"])
            precondition(LauncherResult.search("sysset", applications: [systemSettings]).map(\.name) == ["System Settings"])
            precondition(LauncherResult.search("am", applications: [activityMonitor, systemSettings]).first?.name
                         == "Activity Monitor")
            precondition(LauncherResult.application(swiftTerm).rank(for: "st") == 3)
            precondition(LauncherResult.application(swiftTerm).matchedIndices(for: "st") == [0, 5])
            precondition(LauncherResult.application(activityMonitor).matchedIndices(for: "am") == [0, 9])
            precondition(LauncherResult.application(terminal).matchedIndices(for: "trml") == [0, 2, 3, 7])
            precondition(result.matchedIndices(for: "cafe") == [0, 1, 2, 3])
            precondition(result.matchedIndices(for: "") == [])
            precondition(LauncherResult.application(onePassword).rank(for: "pass") == 2)
            let street = Application(name: "Straße", url: URL(fileURLWithPath: "/Street.app"))
            precondition(LauncherResult.search("strasse", applications: [street]) == [.application(street)])
            precondition(LauncherResult.application(street).matchedIndices(for: "ss") == [4, 4])
            precondition(LauncherResult.search("térm", applications: [terminal]).first == .application(terminal))
            let initials = String(repeating: "a", count: 64)
            let longName = Application(name: String(repeating: "A ", count: 64), url: URL(fileURLWithPath: "/Long.app"))
            precondition(LauncherResult.application(longName).rank(for: initials) == 3)
            precondition(LauncherResult.application(longName).rank(for: initials + "a") == nil)
            precondition(LauncherResult.search("trml", applications: [terminal, activityMonitor]).map(\.name) == ["Terminal"])
            precondition(LauncherResult.search("", applications: [systemSettings]).map(\.name) == ["System Settings"])
            precondition(LauncherResult.search("clip", applications: []).first?.name == "Clipboard History")
            precondition(LauncherResult.search("System Update", applications: []).first?.name == "Software Update")
            precondition(LauncherResult.search("Displays", applications: []).first?.name == "Displays")
            precondition(LauncherResult.search("Dark Mode", applications: []).first?.name == "Appearance")
            precondition(LauncherTheme.frappe.palette.accent != LauncherTheme.macchiato.palette.accent)
            precondition(LauncherTheme.macchiato.palette.accent != LauncherTheme.mocha.palette.accent)
            precondition(LauncherTheme.frappe.palette.accent != LauncherTheme.mocha.palette.accent)
            precondition(ClipboardHistory.summary(for: "Hello") == "5 chars")
            precondition(ClipboardHistory.summary(for: "A") == "1 char")
            precondition(ClipboardHistory.summary(for: "Line 1\nLine 2\nLine 3") == "3 lines · 20 chars")
            let calculator = Application(name: "Calculator", url: URL(fileURLWithPath: "/Calculator.app"))
            let calendar = Application(name: "Calendar", url: URL(fileURLWithPath: "/Calendar.app"))
            let apps = [calculator, calendar, systemSettings]
            var history = LauncherHistory()
            history.record(calendar, for: " CÁL ")
            history.record(calendar, for: "cal")
            history.record(calculator, for: "cal")
            let savedHistory = try JSONEncoder().encode(history)
            let learnedHistory = try JSONDecoder().decode(LauncherHistory.self, from: savedHistory)
            precondition(Array(LauncherResult.search("cal", applications: apps, history: learnedHistory).prefix(2).map(\.name))
                         == ["Calendar", "Calculator"])
            precondition(LauncherResult.search("calc", applications: apps, history: learnedHistory).map(\.name)
                         == ["Calculator"])
            history.record(calendar, for: "")
            precondition(LauncherResult.search("", applications: apps, history: history).map(\.name)
                         == ["Calendar", "Calculator", "System Settings"])
            precondition(LauncherResult.search("", applications: [systemSettings, calendar], history: learnedHistory).map(\.name)
                         == ["Calendar", "System Settings"])
            let tv = Application(name: "TV", url: URL(fileURLWithPath: "/System/Applications/TV.app"))
            let remote = Application(name: "TV Remote Mac", url: URL(fileURLWithPath: "/Applications/TV Remote Mac.app"))
            let tvApps = [tv, remote]
            var tvHistory = LauncherHistory()
            tvHistory.record(tv, for: "tv")
            tvHistory.record(remote, for: "TV")
            precondition(LauncherResult.search("tv", applications: tvApps, history: tvHistory).first == .application(tv))
            tvHistory.record(calendar, for: "cal")
            tvHistory.record(remote, for: " tv ")
            precondition(LauncherResult.search("TV", applications: tvApps, history: tvHistory).first == .application(remote))
            precondition(LauncherResult.search("t", applications: tvApps, history: tvHistory).first == .application(tv))
            precondition(LauncherResult.search("tv", applications: [tv], history: tvHistory) == [.application(tv)])
            tvHistory.record(tv, for: "tv")
            precondition(LauncherResult.search("TV", applications: tvApps, history: tvHistory).first == .application(tv))
            var paneHistory = LauncherHistory()
            let displays = LauncherResult.search("displays", applications: []).first!
            let discord = Application(name: "Discord", url: URL(fileURLWithPath: "/Applications/Discord.app"))
            precondition(LauncherResult.search("dis", applications: [discord]).first == .application(discord))
            paneHistory.record(displays, for: "dis")
            precondition(!paneHistory.hasRecentApplications)
            precondition(LauncherResult.search("dis", applications: [discord], history: paneHistory).first == displays)
            for result in [LauncherResult.settings, .clipboardHistory] {
                var commandHistory = LauncherHistory()
                let app = Application(name: "\(result.name) Helper", url: URL(fileURLWithPath: "/Helper.app"))
                commandHistory.record(result, for: result.name)
                commandHistory.record(result, for: result.name)
                precondition(LauncherResult.search(result.name, applications: [app], history: commandHistory).first == result)
            }
            let utility = Application(name: "Terminal", url: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
            precondition(utility.location == "macOS · Utilities")
            precondition(LauncherShortcut.standard.displayName == "⌃⌥Space")
            precondition(LauncherShortcut.standard.keyParts == ["⌃", "⌥", "Space"])
            let ctrlSpaceEvent = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0,
                windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                isARepeat: false, keyCode: UInt16(kVK_Space)
            )!
            let cmdSpaceEvent = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                isARepeat: false, keyCode: UInt16(kVK_Space)
            )!
            precondition(LauncherShortcut(event: ctrlSpaceEvent)?.displayName == "⌃Space")
            precondition(LauncherShortcut(event: cmdSpaceEvent)?.displayName == "⌘Space")
            precondition(LauncherShortcut.clipboard.conflicts(with: LauncherShortcut(keyCode: LauncherShortcut.clipboard.keyCode,
                                                                                    modifiers: LauncherShortcut.clipboard.modifiers,
                                                                                    key: "v")))
            precondition(!LauncherShortcut.standard.conflicts(with: .clipboard))
            let shortcutData = try JSONEncoder().encode(LauncherShortcut.standard)
            let restored = try JSONDecoder().decode(LauncherShortcut.self, from: shortcutData)
            precondition(restored == .standard)
            precondition(LauncherLayout.expanded.height(resultCount: 6) == 420)
            precondition(LauncherLayout.compact.height(resultCount: 6) == 294)
            precondition(LauncherLayout.compact.height(resultCount: 0) == 124)
            precondition(LauncherTheme.allCases.map(\.title) == ["System", "Latte", "Frappé", "Macchiato", "Mocha"])
            precondition(LauncherAppearance.clampOpacity(0.05) == LauncherAppearance.minOpacity)
            precondition(LauncherAppearance.clampOpacity(1.5) == LauncherAppearance.maxOpacity)
            let customSuite = "psst.appearance.test.\(UUID().uuidString)"
            let customDefaults = UserDefaults(suiteName: customSuite)!
            defer { customDefaults.removePersistentDomain(forName: customSuite) }
            let savedAppearance = LauncherAppearance(theme: .mocha, layout: .compact, opacity: 0.40, animateSelection: false)
            savedAppearance.save(to: customDefaults)
            precondition(LauncherAppearance(defaults: customDefaults) == savedAppearance)
            precondition(savedAppearance.settingsOpacity > savedAppearance.opacity)
            precondition(MidnightPeek.eyeOffset(toward: .zero) == .zero)
            precondition(MidnightPeek.eyeOffset(toward: NSPoint(x: -100, y: 0)) == NSPoint(x: -23, y: 0))
            let menuBarIcon = MidnightPeek.menuBarImage()
            precondition(menuBarIcon.isTemplate && menuBarIcon.size == NSSize(width: 22, height: 18))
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
            checkApplicationRefreshSelection()
            checkLauncherInput()
            print("Search, history, shortcut, appearance, window position, and refresh selection checks passed")
        }
    }
}

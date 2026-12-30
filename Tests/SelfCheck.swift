import AppKit
import Carbon.HIToolbox
import ServiceManagement

// The optimised build drops the message of Swift's own precondition, so a failure on CI would say nothing.
private func precondition(_ condition: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
                          line: UInt = #line) rethrows {
    guard try !condition() else { return }
    FileHandle.standardError.write(Data("Tests/SelfCheck.swift:\(line): check failed. \(message())\n".utf8))
    exit(1)
}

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
        var login = item.loginItem
        login.oldStatus = { .notRegistered }
        if version == "0.1.0" {
            original = item
            try login.enable()
            try Data("invalid plist".utf8).write(to: login.plist)
            precondition(login.status == .notFound)
            try login.enable()
            monitor = item.watchUpgrades { replacements.append($0.path) }
            precondition(monitor != nil)
        }
        let data = try Data(contentsOf: login.plist)
        let job = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        let args = job["ProgramArguments"] as! [String]
        precondition(job["RunAtLoad"] as? Bool == true && args.first == "/usr/bin/open")
        precondition(URL(fileURLWithPath: args.last!).resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path)
        precondition(login.status == .enabled)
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
            precondition(login.status == .notFound)
            try login.disable()
            precondition(!files.fileExists(atPath: login.plist.path))
        }
        try files.removeItem(at: opt)
        try files.removeItem(at: keg)
    }
}

private func checkUpdateFromMenu() throws {
    _ = NSApplication.shared
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("psst-update-\(UUID().uuidString)").resolvingSymlinksInPath()
    defer { try? files.removeItem(at: root) }
    // A stand-in for Homebrew in a temporary folder. The real one is never run.
    func makeKeg(_ version: String) throws -> URL {
        let app = root.appendingPathComponent("Cellar/psst/\(version)/libexec/Psst.app")
        try files.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try files.createSymbolicLink(at: app.appendingPathComponent("Contents/MacOS/Psst"),
                                     withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        return app
    }
    let old = try makeKeg("0.1.8")
    let new = try makeKeg("0.1.9")
    for folder in ["opt", "bin"] {
        try files.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
    }
    let opt = root.appendingPathComponent("opt/psst")
    let calls = root.appendingPathComponent("calls")
    let brew = root.appendingPathComponent("bin/brew")
    let install = "rm '\(opt.path)'; ln -s '\(root.path)/Cellar/psst/0.1.9' '\(opt.path)'"
    func prepare(update: String = "", upgrade: String = "") throws {
        try? files.removeItem(at: opt)
        try? files.removeItem(at: calls)
        try files.createSymbolicLink(at: opt, withDestinationURL: root.appendingPathComponent("Cellar/psst/0.1.8"))
        try """
        #!/bin/sh
        echo "$* ask=$HOMEBREW_NO_ASK" >> '\(calls.path)'
        case "$1" in
        update) :; \(update.isEmpty ? ":" : update) ;;
        upgrade) :; \(upgrade.isEmpty ? ":" : upgrade) ;;
        esac
        """.write(to: brew, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: brew.path)
    }
    func wait(_ what: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(10)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        precondition(condition(), "Timed out: \(what)")
    }

    let launcher = Launcher()
    precondition(launcher.homebrewUpdate == nil && launcher.makeUpdateItem() == nil, "Only a formula install can update itself")
    launcher.homebrewUpdate = HomebrewUpdate(HomebrewInstallation(app: old, home: root)!)
    var messages: [(title: String, text: String)] = []
    var opened: [(app: URL, arguments: [String])] = []
    var opens = true
    var quits = 0
    var dimmed: [Bool] = []
    launcher.showMessage = { messages.append(($0, $1)) }
    launcher.openUpgrade = { app, config, done in
        opened.append((app, config.arguments))
        done(opens, nil)
    }
    launcher.quit = { quits += 1 }
    launcher.dimStatusIcon = { dimmed.append($0) }
    launcher.onShortcutUnavailable = {}
    let item = launcher.makeUpdateItem()!
    func update() {
        messages = []; opened = []; dimmed = []; quits = 0
        precondition(item.action == #selector(Launcher.updatePsst) && item.title == "Update Psst…")
        launcher.updatePsst()
        precondition(item.action == nil && item.title == "Updating Psst…" && dimmed == [true])
        launcher.updatePsst() // A second click must not start Homebrew twice.
        wait("the update") { dimmed == [true, false] }
        wait("a result") { !messages.isEmpty || quits > 0 }
        precondition(item.action != nil && item.title == "Update Psst…")
    }

    // Nothing new: it says so, and Psst keeps running.
    try prepare()
    update()
    let log = try String(contentsOf: calls, encoding: .utf8)
    precondition(log == "update ask=1\nupgrade --formula psst ask=1\n", log)
    precondition(messages.count == 1 && messages[0].title == "Psst is up to date" && opened.isEmpty && quits == 0)

    // Homebrew switches the link before it finishes. Psst restarts once, and only after Homebrew is done.
    let finish = root.appendingPathComponent("finish")
    try prepare(upgrade: "\(install); while [ ! -f '\(finish.path)' ]; do sleep 0.05; done")
    launcher.watchHomebrewUpgrades()
    messages = []; opened = []; dimmed = []
    launcher.updatePsst()
    wait("the new link") { opt.resolvingSymlinksInPath().path.hasSuffix("0.1.9") }
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    precondition(opened.isEmpty && quits == 0, "Psst must not restart while Homebrew is still working")
    try Data().write(to: finish)
    wait("the restart") { quits > 0 }
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    precondition(quits == 1 && opened.count == 1 && opened[0].app.path == new.path && messages.isEmpty)
    precondition(opened[0].arguments == [Launcher.updatedArgument], "The new version must say that it was updated")

    // An unrelated broken tap, or a failed clean-up afterwards, doesn't matter once the new version is installed.
    try prepare(update: "exit 1", upgrade: "\(install); echo 'Error: clean-up failed'; exit 1")
    update()
    precondition(quits == 1 && messages.isEmpty)

    // If the new version won't open, the old one stays and says so.
    opens = false
    try prepare(upgrade: install)
    update()
    precondition(quits == 0 && messages.count == 1 && messages[0].title.contains("couldn’t reopen"))
    launcher.hotKeys.unregisterAll()

    // Failures are explained in Homebrew's words. Offline must never look like "up to date".
    try prepare(upgrade: "echo '==> Upgrading'; echo 'Error: Build failed' >&2; echo 'More log'; exit 1")
    update()
    precondition(messages[0].title == "Couldn’t update Psst" && messages[0].text == "Build failed", messages[0].text)
    try prepare(update: "echo 'Error: Fetching the tap failed!' >&2; exit 1")
    update()
    precondition(messages[0].title == "Couldn’t update Psst" && messages[0].text.contains("internet connection")
                 && messages[0].text.hasSuffix("Fetching the tap failed!"), messages[0].text)
    try files.removeItem(at: brew)
    update()
    precondition(messages[0].title == "Couldn’t update Psst" && !messages[0].text.isEmpty)
    precondition(HomebrewUpdate.reason(in: "") == "Homebrew stopped without saying why.")
}

private func checkOpenAtLogin() throws {
    _ = NSApplication.shared
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("psst-login-\(UUID().uuidString)")
    defer { try? files.removeItem(at: root) }
    // Never touches the real login items: a temporary home, and a stand-in for the old macOS registration.
    let app = root.appendingPathComponent("Applications/Psst.app")
    var old = SMAppService.Status.notRegistered
    var removals = 0
    var oldRefuses = false
    var item = LoginItem(app: app, home: root)
    item.oldStatus = { old }
    item.removeOld = {
        removals += 1
        if oldRefuses { throw POSIXError(.EPERM) }
        old = .notRegistered
    }
    let suite = "psst.login.test"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = ShortcutSettings(update: { _ in true }, updateAppearance: { _ in },
                                    clipboard: ClipboardHistory(defaults: defaults), updateClipboard: { true }, loginItem: item)
    let toggle = settings.loginSwitch
    func press() { precondition(toggle.accessibilityPerformPress()) }
    func job() throws -> [String: Any] {
        try PropertyListSerialization.propertyList(from: Data(contentsOf: item.plist), format: nil) as! [String: Any]
    }

    press()
    precondition(!toggle.isOn && settings.loginInfo.stringValue.contains("Applications folder"))
    let executable = app.appendingPathComponent("Contents/MacOS/Psst")
    try files.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
    try files.createSymbolicLink(at: executable, withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))

    // macOS refuses to touch the old item after an update. Turning it on and off must work anyway.
    old = .requiresApproval
    oldRefuses = true
    press()
    precondition(toggle.isOn && item.status == .enabled && removals == 1, "Open at login must turn on after an update")
    precondition(!settings.loginInfo.stringValue.contains("Couldn’t"), "A working switch must not show an error")
    precondition(try! job()["ProgramArguments"] as! [String] == ["/usr/bin/open", "-g", app.path])
    precondition(try! job()["RunAtLoad"] as? Bool == true)
    press()
    precondition(!toggle.isOn && item.status == .notRegistered && !files.fileExists(atPath: item.plist.path),
                 "Turning off with an unremovable obsolete item must not trap the switch on")

    // An item from an earlier version shows as on, is replaced when turned on, and can be turned off.
    oldRefuses = false
    old = .enabled
    precondition(item.status == .enabled)
    try item.enable()
    precondition(old == .notRegistered && item.status == .enabled)
    old = .enabled
    try item.disable()
    precondition(old == .notRegistered && item.status == .notRegistered)

    // At launch, only a working old item is moved over, and the user's choice never changes.
    for status in [SMAppService.Status.notRegistered, .requiresApproval, .notFound] {
        old = status
        item.replaceOld()
        precondition(!files.fileExists(atPath: item.plist.path), "Psst must not turn on a login item by itself")
    }
    old = .enabled
    item.replaceOld()
    precondition(old == .notRegistered && files.fileExists(atPath: item.plist.path) && item.status == .enabled)
    try item.disable()

    // The second open request at sign-in is ignored once. Later ones, and those with no known sign-in, are not.
    let signIn = Date()
    func launcher(_ date: Date?) -> Launcher {
        let launcher = Launcher()
        launcher.signInDate = date
        return launcher
    }
    let early = launcher(signIn)
    precondition(!early.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false) && !early.panel.isVisible)
    precondition(!early.isRepeatedSignInOpen(now: signIn.addingTimeInterval(5)), "Opening Psst by hand must still work")
    precondition(launcher(signIn).isRepeatedSignInOpen(now: signIn.addingTimeInterval(59)))
    precondition(!launcher(signIn).isRepeatedSignInOpen(now: signIn.addingTimeInterval(61)))
    precondition(!launcher(signIn).isRepeatedSignInOpen(now: signIn.addingTimeInterval(-5)))
    precondition(!launcher(nil).isRepeatedSignInOpen())
    if let date = LoginItem.signInDate() { precondition(date <= Date()) }

    let moved = LoginItem(app: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1/d/Psst.app"), home: root)
    precondition(moved.app.path == "/Applications/Psst.app")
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

    // The pill slides between segments, can turn around halfway, and never overshoots.
    func settle() -> [CGFloat] {
        var path = [layout.slidePosition]
        while layout.slidePosition != CGFloat(layout.selectedSegment), path.count < 200 {
            layout.advanceSlide(by: 1.0 / 120)
            path.append(layout.slidePosition)
        }
        return path
    }
    withDisplayOptions {
        let leftArrow = key(String(UnicodeScalar(NSLeftArrowFunctionKey)!), code: kVK_LeftArrow)
        _ = settle()
        layout.keyDown(with: leftArrow)
        precondition(layout.selectedSegment == 0 && layout.slidePosition == 1, "The pill must start from the old segment")
        let path = settle()
        precondition(path.count > 12 && path.count < 72, "The slide must take about a third of a second, took \(path.count) frames")
        precondition(zip(path, path.dropFirst()).allSatisfy { $0 >= $1 } && path.last == 0, "The slide must not overshoot")
        layout.keyDown(with: rightArrow)
        for _ in 0..<6 { layout.advanceSlide(by: 1.0 / 120) }
        let halfway = layout.slidePosition
        precondition(halfway > 0 && halfway < 1)
        layout.keyDown(with: leftArrow)
        precondition(layout.slidePosition == halfway, "A new choice must carry on from where the pill is")
        precondition(settle().last == 0)
        layout.selectedSegment = 1
        precondition(layout.slidePosition == 1, "Opening Settings must not animate")
    }
    withDisplayOptions(reduceMotion: true) {
        layout.selectedSegment = 0
        layout.keyDown(with: rightArrow)
        precondition(layout.slidePosition == 1, "Reduce Motion must stop the slide")
    }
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

private func checkApplicationDiscovery() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("psst-apps-\(UUID().uuidString)").resolvingSymlinksInPath()
    defer { try? files.removeItem(at: root) }
    func bundle(_ path: String) throws -> URL {
        let url = root.appendingPathComponent(path)
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    let apps = root.appendingPathComponent("Apps")
    let target = try bundle("Elsewhere/Linked.app")
    let hidden = try bundle("Elsewhere/Browser.app")
    let trashed = try bundle(".Trash/Trashed.app")
    let link = apps.appendingPathComponent("Linked.app")
    try files.createDirectory(at: apps, withIntermediateDirectories: true)
    try files.createSymbolicLink(at: link, withDestinationURL: target)
    // Linked apps next to vendor folders: scan order varies, so mix enough of them that some are neighbours.
    var expected = [link]
    for index in 0..<12 {
        let other = try bundle("Elsewhere/Other\(index).app")
        let otherLink = apps.appendingPathComponent("Other\(index).app")
        try files.createSymbolicLink(at: otherLink, withDestinationURL: other)
        expected += [otherLink, try bundle("Apps/Vendor\(index)/Inner\(index).app")]
    }
    let browser = apps.appendingPathComponent(".Browser.app")
    try files.createSymbolicLink(at: browser, withDestinationURL: hidden)
    let deleted = root.appendingPathComponent("Apps/Deleted.app")

    let found = Application.find(in: [apps], extras: [browser], running: [target, hidden, deleted, trashed])
    precondition(Set(found.map(\.url.path)) == Set((expected + [browser]).map(\.path)) && found.count == expected.count + 1,
                 "Each installed app must be listed once, and removed apps never")
    precondition(found.first { $0.url.path == link.path }!.resolvedURL == target.resolvingSymlinksInPath())

    let installed = Application.installed()
    for path in ["/Applications/Safari.app", "/System/Library/CoreServices/Finder.app",
                 "/System/Library/CoreServices/Applications/Keychain Access.app"] where files.fileExists(atPath: path) {
        precondition(installed.filter { $0.url.path == path }.count == 1, "\(path) must be listed once")
    }
    precondition(Set(installed.map(\.resolvedURL)).count == installed.count)
}

private func checkLaunching() throws {
    _ = NSApplication.shared
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent("psst-launch-\(UUID().uuidString)")
    defer { try? files.removeItem(at: root) }
    let app = Application(name: "Zebra", url: root.appendingPathComponent("Zebra.app"))
    try files.createDirectory(at: app.url, withIntermediateDirectories: true)

    let launcher = Launcher()
    launcher.configurePanel()
    launcher.history = LauncherHistory()
    var launched: [URL] = []
    launcher.launchApplication = { url, _, _ in launched.append(url) }
    launcher.refreshing = true // Keep the real app list out of this check.
    launcher.applications = [app]
    launcher.search.stringValue = "zebra"
    launcher.updateResults()
    precondition(!launcher.table.acceptsFirstResponder, "Clicking a row must leave typing in the search field")

    // The hidden panel updates on the next main loop pass, which can take a while on a busy machine.
    func eventually(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return condition()
    }
    func dotIsHidden() -> Bool {
        (launcher.table.view(atColumn: 0, row: 0, makeIfNecessary: true) as! LauncherResultCell).runningDot.isHidden
    }
    launcher.search.stringValue = ""
    launcher.updateResults()
    precondition(launcher.openTrigger.titleText == "Open" && dotIsHidden())
    launcher.runningApps.runningByURL[app.resolvedURL] = .current
    launcher.runningAppsChanged()
    precondition(eventually { launcher.openTrigger.titleText == "Switch" && !dotIsHidden() }, "A hidden panel must learn that an app started")
    launcher.runningApps.runningByURL.removeAll()
    launcher.runningAppsChanged()
    precondition(eventually { launcher.openTrigger.titleText == "Open" && dotIsHidden() }, "A hidden panel must learn that an app quit")

    func pressReturn(repeating: Bool) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                     context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                     isARepeat: repeating, keyCode: UInt16(kVK_Return))!
        precondition(launcher.handlePanelKey(event))
    }
    pressReturn(repeating: true)
    precondition(launched.isEmpty, "Holding Return must not open whatever is selected next")
    pressReturn(repeating: false)
    precondition(launched == [app.url] && launcher.pendingLaunchID != nil)
    launcher.pendingLaunchID = nil
    // Opening clears the search in the background. Let that finish before the next step.
    var flushed = false
    DispatchQueue.main.async { flushed = true }
    precondition(eventually { flushed })

    // Deleted while still running: never handed to macOS, dropped from the list, and explained.
    launcher.runningApps.runningByURL[app.resolvedURL] = .current
    try files.removeItem(at: app.url)
    launcher.openSelection()
    precondition(launched.count == 1 && launcher.pendingLaunchID == nil && launcher.applications.isEmpty)
    precondition(!launcher.statusMessage.isHidden && launcher.statusMessage.stringValue.contains("Zebra"))
    launcher.applyApplicationRefresh([Application(name: "Other", url: root)])
    precondition(!launcher.statusMessage.isHidden, "A background refresh must keep the message")
    launcher.prepareForPresentation(clipboardMode: false)
    precondition(launcher.statusMessage.isHidden, "The next open must start clean")

    // Command+Q quits the selected running app instead of Psst; Command+W routes through dismiss().
    let runningApp = Application(name: "Other", url: root)
    launcher.applications = [runningApp]
    launcher.runningApps.runningByURL[runningApp.resolvedURL] = .current
    launcher.search.stringValue = ""
    launcher.updateResults()
    var terminated: [NSRunningApplication] = []
    launcher.terminateApplication = { terminated.append($0); return true }
    let cmdQ = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                windowNumber: 0, context: nil, characters: "q", charactersIgnoringModifiers: "q",
                                isARepeat: false, keyCode: UInt16(kVK_ANSI_Q))!
    precondition(launcher.handlePanelKey(cmdQ) && terminated.count == 1)

    launcher.previewingFromSettings = true
    launcher.panel.performClose(nil)
    precondition(!launcher.previewingFromSettings, "performClose must route through dismiss()")

    launcher.setClipboardMode(true)
    precondition(launcher.table.accessibilityLabel() == "Clipboard History")
    launcher.setClipboardMode(false)
    precondition(launcher.table.accessibilityLabel() == "Applications")

    // Application.== must include resolvedURL so symlink retargets refresh properly.
    let targetA = root.appendingPathComponent("TargetA.app")
    let targetB = root.appendingPathComponent("TargetB.app")
    let linkURL = root.appendingPathComponent("Link.app")
    try files.createDirectory(at: targetA, withIntermediateDirectories: true)
    try files.createDirectory(at: targetB, withIntermediateDirectories: true)
    try files.createSymbolicLink(at: linkURL, withDestinationURL: targetA)
    let beforeRetarget = Application(name: "Link", url: linkURL)
    try files.removeItem(at: linkURL)
    try files.createSymbolicLink(at: linkURL, withDestinationURL: targetB)
    let afterRetarget = Application(name: "Link", url: linkURL)
    precondition(beforeRetarget != afterRetarget, "Application.== must compare resolvedURL")
}

private func checkSystemThemeColors() {
    func brightness(_ color: NSColor, _ name: NSAppearance.Name) -> CGFloat {
        var value: CGFloat = 0
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance { value = color.usingColorSpace(.sRGB)!.brightnessComponent }
        return value
    }
    let launcher = Launcher()
    launcher.appearance = LauncherAppearance(theme: .system, layout: .expanded)
    // Build the text in light mode, then draw it in both modes.
    NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance { launcher.configurePanel() }
    for text in [launcher.search.placeholderAttributedString!, launcher.sectionLabel.attributedStringValue] {
        let color = text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor
        precondition(brightness(color, .aqua) < 0.5 && brightness(color, .darkAqua) > 0.5,
                     "System theme text must follow light and dark mode")
    }
}

/// Runs a check as if these macOS accessibility settings were on.
private func withDisplayOptions(contrast: Bool = false, reduceMotion: Bool = false,
                                reduceTransparency: Bool = false, _ body: () -> Void) {
    let saved = (DisplayOptions.increaseContrast, DisplayOptions.reduceMotion, DisplayOptions.reduceTransparency)
    defer {
        (DisplayOptions.increaseContrast, DisplayOptions.reduceMotion, DisplayOptions.reduceTransparency) = saved
    }
    DisplayOptions.increaseContrast = { contrast }
    DisplayOptions.reduceMotion = { reduceMotion }
    DisplayOptions.reduceTransparency = { reduceTransparency }
    body()
}

/// Draws a view on an opaque background and returns the colour of a pixel, counted from the top left.
/// Reads the raw bytes, because NSBitmapImageRep.colorAt converts to another colour space.
private func pixels(of view: NSView, size: NSSize, on background: NSColor, appearance: NSAppearance) -> (Int, Int) -> NSColor {
    let width = Int(size.width), height = Int(size.height)
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    view.frame = NSRect(origin: .zero, size: size)
    view.appearance = appearance
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    appearance.performAsCurrentDrawingAppearance {
        background.setFill()
        view.bounds.fill()
        view.draw(view.bounds)
    }
    NSGraphicsContext.restoreGraphicsState()
    let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
    return { x, y in
        let pixel = bytes + (y * width + x) * 4
        return NSColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
}

private func checkReadability() {
    // Measured here from scratch, so a mistake in the app's own contrast maths can't hide itself.
    func parts(_ color: NSColor) -> [Double] {
        let c = color.usingColorSpace(.sRGB)!
        return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map(Double.init)
    }
    func ratio(_ text: NSColor, _ background: NSColor) -> Double {
        let t = parts(text), b = parts(background)
        func light(_ c: [Double]) -> Double {
            zip(c, [0.2126, 0.7152, 0.0722]).map { v, w in w * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)) }.reduce(0, +)
        }
        let first = light((0..<3).map { t[$0] * t[3] + b[$0] * (1 - t[3]) }), second = light(Array(b[0..<3]))
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }
    func solid(_ color: NSColor) -> NSColor { color.usingColorSpace(.sRGB)! }

    for theme in LauncherTheme.allCases {
        // The launcher and Settings draw on a visual effect view, which uses these versions of the system colours.
        // The plain versions must work too.
        let modes: [NSAppearance.Name] = theme == .system ? [.aqua, .darkAqua, .vibrantLight, .vibrantDark]
            : [theme.palette.isLight ? .vibrantLight : .vibrantDark]
        for mode in modes {
            let appearance = NSAppearance(named: mode)!
            var normalRow: [Double] = []
            for contrast in [false, true] {
                withDisplayOptions(contrast: contrast) {
                    appearance.performAsCurrentDrawingAppearance {
                        let palette = theme.palette, base = solid(palette.base), minimum = contrast ? 7.0 : 4.5
                        let pill = SelectionPillView()
                        pill.theme = theme
                        let row = pixels(of: pill, size: NSSize(width: 60, height: 44), on: base, appearance: appearance)
                        let selected = theme.selectedPalette
                        for (name, color, onRow) in [("text", palette.text, selected.text), ("subtext", palette.subtext, selected.subtext),
                                                     ("accent", palette.accentText, selected.accentText)] {
                            precondition(ratio(color, base) >= minimum, "\(theme) \(mode.rawValue) \(name) is hard to read")
                            // Top, middle and bottom of the selected row, away from its border.
                            for y in [5, 22, 38] {
                                precondition(ratio(onRow, row(30, y)) >= minimum - 0.05,
                                             "\(theme) \(mode.rawValue) \(name) is hard to read on the selected row")
                            }
                        }
                        precondition(ratio(palette.muted, base) >= minimum, "\(theme) \(mode.rawValue) hints are hard to read")
                        precondition(ratio(palette.green, base) >= 3, "\(theme) \(mode.rawValue) running dot is hard to see")
                        let accentKeycap = KeycapView("↵")
                        accentKeycap.isAccent = true
                        for (name, view) in [("keycap", KeycapView("Esc") as NSView), ("version", VersionPillView("v1")),
                                             ("accent keycap", accentKeycap)] {
                            (view as? KeycapView)?.theme = theme
                            (view as? VersionPillView)?.theme = theme
                            let label = view.subviews.compactMap { $0 as? NSTextField }.first!
                            let chip = pixels(of: view, size: NSSize(width: 60, height: 20), on: base, appearance: appearance)
                            precondition(ratio(label.textColor!, chip(30, 10)) >= minimum - 0.05,
                                         "\(theme) \(mode.rawValue) \(name) is hard to read")
                        }
                        // Settings controls, drawn on a card. A label of solid blocks shows the text colour itself.
                        let glass = GlassCardView()
                        glass.theme = theme
                        let card = pixels(of: glass, size: NSSize(width: 60, height: 40), on: base, appearance: appearance)(30, 20)
                        for active in [true, false] {
                            for accent in [false, true] {
                                for pressed in [false, true] {
                                    let shown = ["███", ""].map { title -> NSColor in
                                        let button = ThemePushButton(title: title)
                                        button.theme = theme
                                        button.isWindowActive = active
                                        button.isAccent = accent
                                        button.isHighlighted = pressed
                                        return pixels(of: button, size: NSSize(width: 80, height: 26), on: card, appearance: appearance)(40, 13)
                                    }
                                    precondition(ratio(shown[0], shown[1]) >= minimum - 0.1, "\(theme) \(mode.rawValue) Settings button is hard "
                                                 + "to read (active \(active), accent \(accent), pressed \(pressed))")
                                }
                            }
                            let shown = ["███", ""].map { title -> (Int, Int) -> NSColor in
                                let control = ThemeSegmentedControl(labels: [title, title])
                                control.theme = theme
                                control.isWindowActive = active
                                control.selectedSegment = 0
                                return pixels(of: control, size: NSSize(width: 168, height: 26), on: card, appearance: appearance)
                            }
                            for x in [42, 126] {
                                precondition(ratio(shown[0](x, 13), shown[1](x, 13)) >= minimum - 0.1,
                                             "\(theme) \(mode.rawValue) Window mode is hard to read (active \(active), selected \(x == 42))")
                            }
                        }
                        let border = ratio(row(30, 1), base)
                        let onRow = [selected.text, selected.subtext, selected.accentText].map { ratio($0, row(30, 22)) }
                        if contrast {
                            precondition(zip(onRow, normalRow).allSatisfy { $0 >= $1 - 0.05 }, "Increase Contrast must not lower contrast in \(theme)")
                            precondition(border >= 4.5, "Increase Contrast must outline the selected row in \(theme)")
                        }
                        normalRow = onRow
                    }
                }
            }
        }
    }

    for mode in [NSAppearance.Name.vibrantLight, .vibrantDark] {
        NSAppearance(named: mode)!.performAsCurrentDrawingAppearance {
            let selected = LauncherTheme.system.selectedPalette
            precondition(ratio(selected.subtext, solid(selected.base)) > 7 && ratio(selected.subtext, solid(selected.base))
                         == ratio(selected.text, solid(selected.base)), "The selected row's second line must stay strong")
        }
    }

    // The System theme uses whatever accent colour the user picked.
    for mode in [NSAppearance.Name.vibrantLight, .vibrantDark] {
        NSAppearance(named: mode)!.performAsCurrentDrawingAppearance {
            for accent in [NSColor.systemBlue, .systemPurple, .systemPink, .systemRed, .systemOrange, .systemYellow, .systemGreen, .systemGray] {
                var tokens = LauncherTheme.system.tokens
                tokens.accent = accent
                let isLight = mode == .vibrantLight, base = solid(tokens.base)
                let row = base.blended(withFraction: isLight ? 0.14 : 0.20, of: solid(accent))!
                for (background, onSelection) in [(base, false), (row, true)] {
                    let palette = tokens.readable(isLight: isLight, increaseContrast: false, onSelection: onSelection)
                    precondition(ratio(palette.accentText, background) >= 4.5, "Matched letters are hard to read with \(accent)")
                }
            }
        }
    }
}

private func checkVoiceOver() {
    let probe = SettingsActionProbe()
    let launcher = Launcher()
    launcher.configurePanel()
    let buttons: [(LauncherButton, String, NSAccessibility.Role)] = [
        (launcher.openTrigger, "Open", .button), (launcher.peekBadge, "Open Psst Settings", .button),
        (launcher.clipboardPill, "Clipboard History", .checkBox)
    ]
    for (index, (button, label, role)) in buttons.enumerated() {
        button.target = probe
        button.action = #selector(SettingsActionProbe.activate(_:))
        button.isEnabled = true
        precondition(button.isAccessibilityElement() && button.accessibilityRole() == role && button.accessibilityLabel() == label,
                     "VoiceOver must find the \(label) button")
        precondition(button.accessibilityPerformPress() && probe.count == index + 1, "VoiceOver must be able to press \(label)")
        button.isEnabled = false
        precondition(!button.isAccessibilityEnabled() && !button.accessibilityPerformPress() && probe.count == index + 1)
    }
    launcher.openTrigger.titleText = "Switch"
    precondition(launcher.openTrigger.accessibilityLabel() == "Switch")
    launcher.clipboardPill.isActive = true
    precondition(launcher.clipboardPill.accessibilityValue() as? Int == 1)

    // What VoiceOver can reach inside a row.
    func spoken(_ element: Any) -> [String] {
        guard let element = element as? NSAccessibilityProtocol else { return [] }
        if (element as? NSView)?.isHidden == true { return [] }
        return [element.accessibilityLabel()].compactMap { $0 } + (element.accessibilityChildren() ?? []).flatMap(spoken)
    }
    for running in [true, false] {
        let cell = LauncherResultCell(frame: NSRect(x: 0, y: 0, width: 560, height: 48))
        cell.display(name: "Mail", matchedIndices: [], location: "Applications", icon: nil, tooltip: nil, isRunning: running,
                     shortcutNumber: 1, isSelected: false,
                     appearance: LauncherAppearance(theme: .mocha, layout: .expanded))
        precondition(spoken(cell).contains("Running") == running, "VoiceOver must say which apps are running")
    }
}

private func checkPillarsFeatures() {
    _ = NSApplication.shared

    // 1. Multi-word alternate name ranking & matchedAlias for apps
    let sysSettings = Application(
        name: "System Settings",
        url: URL(fileURLWithPath: "/System/Applications/System Settings.app"),
        alternateNames: ["System Preferences", "Preferences", "Settings"]
    )
    let calendar = Application(
        name: "Calendar",
        url: URL(fileURLWithPath: "/System/Applications/Calendar.app"),
        alternateNames: ["iCal"]
    )
    let sysPrefResults = LauncherResult.search("sys pref", applications: [sysSettings, calendar])
    precondition(sysPrefResults.first == .application(sysSettings), "\"sys pref\" must match System Settings")
    precondition(sysPrefResults.first?.matchedAlias(for: "sys pref") == "System Preferences")
    let icalResults = LauncherResult.search("ical", applications: [sysSettings, calendar])
    precondition(icalResults.first == .application(calendar), "\"ical\" must match Calendar")
    precondition(icalResults.first?.matchedAlias(for: "ical") == "iCal")
    let calResults = LauncherResult.search("cal", applications: [calendar])
    precondition(calResults.first?.matchedAlias(for: "cal") == nil, "Primary name match must not show alternate alias")

    // 2. Modifier footer transitions + ⌘↵ Reveal in Finder + ⌥↵ Copy Path
    let launcher = Launcher()
    launcher.configurePanel()
    let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
    let finder = Application(name: "Finder", url: finderURL)
    launcher.applications = [finder, sysSettings]
    launcher.updateResults()
    precondition(launcher.results.first == .application(finder))

    let cmdFlags = NSEvent.modifierFlagsEvent(modifierFlags: .command, windowNumber: launcher.panel.windowNumber)
    if let cmdFlags { launcher.handleFlagsChanged(cmdFlags) }
    launcher.activeModifierFlags = .command
    launcher.updateFooterForCurrentState()
    precondition(launcher.openTrigger.titleText == "Reveal in Finder" && launcher.openTrigger.keyText == "⌘↵")

    launcher.activeModifierFlags = .option
    launcher.updateFooterForCurrentState()
    precondition(launcher.openTrigger.titleText == "Copy Path" && launcher.openTrigger.keyText == "⌥↵")

    launcher.activeModifierFlags = []
    launcher.updateFooterForCurrentState()
    precondition(launcher.openTrigger.keyText == "↵" && launcher.navigateKey.text == "↑↓")

    var revealedURLs: [URL] = []
    launcher.revealInFinder = { revealedURLs = $0 }
    let cmdReturn = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: launcher.panel.windowNumber, context: nil, characters: "\r",
        charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: UInt16(kVK_Return)
    )!
    precondition(launcher.handlePanelKey(cmdReturn))
    precondition(revealedURLs == [finderURL], "⌘↵ must reveal selected application in Finder")

    var copiedValues: [String] = []
    launcher.copyPathToPasteboard = { copiedValues.append($0); return true }
    let optReturn = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .option, timestamp: 0,
        windowNumber: launcher.panel.windowNumber, context: nil, characters: "\r",
        charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: UInt16(kVK_Return)
    )!
    precondition(launcher.handlePanelKey(optReturn))
    precondition(copiedValues == [finderURL.path], "⌥↵ must copy selected application path")

    // Pane URL copy via ⌥↵
    launcher.search.stringValue = "displays"
    launcher.updateResults()
    if case let .systemSetting(pane) = launcher.results.first {
        copiedValues.removeAll()
        launcher.activeModifierFlags = .option
        launcher.updateFooterForCurrentState()
        precondition(launcher.openTrigger.titleText == "Copy URL" && launcher.openTrigger.keyText == "⌥↵")
        precondition(launcher.handlePanelKey(optReturn))
        precondition(copiedValues == [pane.url.absoluteString], "⌥↵ must copy System Settings URL")
    } else {
        preconditionFailure("Expected Displays pane to match \"displays\"")
    }

    // 3. Inline clipboard preview (⌘Y, empty-search Space, Esc closes preview only, non-empty search Space ignored)
    launcher.setClipboardMode(true)
    launcher.results = [
        .clipboardEntry("First line\nSecond line\nThird line"),
        .clipboardEntry("Another clip")
    ]
    launcher.renderedQuery = ""
    launcher.renderedClipboardMode = true
    launcher.needsTableReload = false
    launcher.table.reloadData()
    launcher.table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    launcher.updateFooterForCurrentState()

    let cmdY = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: launcher.panel.windowNumber, context: nil, characters: "y",
        charactersIgnoringModifiers: "y", isARepeat: false, keyCode: UInt16(kVK_ANSI_Y)
    )!
    precondition(launcher.handlePanelKey(cmdY) && launcher.clipboardPreviewOpen && !launcher.clipboardPreview.isHidden)
    precondition(launcher.clipboardPreview.textView.string == "First line\nSecond line\nThird line")

    launcher.table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
    precondition(launcher.clipboardPreview.textView.string == "Another clip", "Preview must follow table selection")

    let esc = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: launcher.panel.windowNumber, context: nil, characters: "\u{1b}",
        charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: UInt16(kVK_Escape)
    )!
    precondition(launcher.handlePanelKey(esc))
    precondition(!launcher.clipboardPreviewOpen && launcher.showingClipboard, "Esc must close preview without leaving clipboard mode")

    let space = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: launcher.panel.windowNumber, context: nil, characters: " ",
        charactersIgnoringModifiers: " ", isARepeat: false, keyCode: UInt16(kVK_Space)
    )!
    precondition(launcher.handlePanelKey(space) && launcher.clipboardPreviewOpen, "Space on empty search must open preview")
    launcher.setClipboardPreviewOpen(false)
    launcher.search.stringValue = "abc"
    precondition(!launcher.handlePanelKey(space) && !launcher.clipboardPreviewOpen, "Space with active query must type into search")

    // → at the end of the search expands the selected clip, ← goes back. Inside the text they move the cursor.
    func arrow(_ code: Int, _ character: Int) -> NSEvent {
        let text = String(UnicodeScalar(character)!)
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0,
                                windowNumber: launcher.panel.windowNumber, context: nil, characters: text,
                                charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code))!
    }
    let right = arrow(kVK_RightArrow, NSRightArrowFunctionKey), left = arrow(kVK_LeftArrow, NSLeftArrowFunctionKey)
    launcher.panel.makeFirstResponder(launcher.search)
    let searchEditor = launcher.search.currentEditor()!
    searchEditor.selectedRange = NSRange(location: 1, length: 0)
    precondition(!launcher.handlePanelKey(right) && !launcher.clipboardPreviewOpen, "→ inside the search text must move the cursor")
    searchEditor.selectedRange = NSRange(location: 0, length: 3)
    precondition(!launcher.handlePanelKey(right) && !launcher.clipboardPreviewOpen, "→ with selected text must move the cursor")
    searchEditor.selectedRange = NSRange(location: 3, length: 0)
    precondition(!launcher.expandGroup.isHidden, "The footer must show how to expand a clip")
    precondition(launcher.handlePanelKey(right) && launcher.clipboardPreviewOpen, "→ must expand the selected clip")
    precondition(launcher.closeKey.text == "←" && launcher.expandGroup.isHidden)
    precondition(launcher.handlePanelKey(right) && launcher.clipboardPreviewOpen)
    // Page Down reaches the last line of a clip that is too long even when expanded.
    let longClip = (1...80).map { "Line \($0)" }.joined(separator: "\n")
    launcher.clipboardPreview.display(text: longClip, summary: "", theme: .mocha, layout: .expanded)
    launcher.panel.contentView!.layoutSubtreeIfNeeded()
    let previewText = launcher.clipboardPreview.textView
    let pageDown = arrow(kVK_PageDown, NSPageDownFunctionKey), pageUp = arrow(kVK_PageUp, NSPageUpFunctionKey)
    precondition(launcher.handlePanelKey(pageDown) && previewText.visibleRect.minY > 0, "Page Down must scroll the expanded clip")
    for _ in 0..<20 { _ = launcher.handlePanelKey(pageDown) }
    precondition(previewText.visibleRect.maxY >= previewText.frame.height - 1 && previewText.frame.height > 1000,
                 "Page Down must reach the end of the clip")
    for _ in 0..<20 { _ = launcher.handlePanelKey(pageUp) }
    precondition(previewText.visibleRect.minY <= 0, "Page Up must return to the start of the clip")
    precondition(launcher.handlePanelKey(left) && !launcher.clipboardPreviewOpen && launcher.showingClipboard, "← must go back to the list")
    precondition(!launcher.handlePanelKey(left), "← in the list must move the cursor")
    launcher.showingClipboard = false
    precondition(!launcher.handlePanelKey(right) && !launcher.clipboardPreviewOpen, "Arrows must do nothing special in app search")
    launcher.showingClipboard = true

    // 4. First-launch flag & clearTopLeft round-trip
    let suite = "psst.pillars.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    precondition(!PreferencesStore.hasShownFirstLaunch(in: defaults))
    PreferencesStore.markFirstLaunchShown(in: defaults)
    precondition(PreferencesStore.hasShownFirstLaunch(in: defaults))
    PreferencesStore.saveTopLeft(NSPoint(x: 120, y: 640), to: defaults)
    precondition(PreferencesStore.loadTopLeft(from: defaults) == NSPoint(x: 120, y: 640))
    PreferencesStore.clearTopLeft(in: defaults)
    precondition(PreferencesStore.loadTopLeft(from: defaults) == nil)

    // 5. Accessibility polish checks: decorative hints hidden, swatch arrow nav, Space key on LauncherButton
    let swatch = ThemeSwatchButton(theme: .mocha)
    var moveDelta = 0
    swatch.onMoveSelection = { moveDelta = $0 }
    let rightArrow = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: 0, context: nil, characters: "",
        charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(kVK_RightArrow)
    )!
    let leftArrow = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: 0, context: nil, characters: "",
        charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(kVK_LeftArrow)
    )!
    swatch.keyDown(with: rightArrow)
    precondition(moveDelta == 1, "Right arrow on swatch must advance selection")
    swatch.keyDown(with: leftArrow)
    precondition(moveDelta == -1, "Left arrow on swatch must move selection backward")

    let probe = SettingsActionProbe()
    let fkaButton = ActionPillButton(title: "Test")
    fkaButton.target = probe
    fkaButton.action = #selector(SettingsActionProbe.activate(_:))
    fkaButton.keyDown(with: space)
    precondition(probe.count == 1, "Space key must activate LauncherButton")

    // Verify LauncherResultCell hides decorative return/shortcut hints from VoiceOver
    let cell = LauncherResultCell(frame: NSRect(x: 0, y: 0, width: 560, height: 48))
    cell.display(name: "Mail", matchedIndices: [], location: "Applications", icon: nil, tooltip: nil,
                 isRunning: false, shortcutNumber: 2, isSelected: true,
                 appearance: LauncherAppearance(theme: .mocha, layout: .expanded))
    func allAccessibleValues(_ element: Any) -> [String] {
        guard let el = element as? NSAccessibilityProtocol else { return [] }
        let label = el.isAccessibilityElement() ? (el.accessibilityValue() as? String) : nil
        return [label].compactMap { $0 } + (el.accessibilityChildren() ?? []).flatMap(allAccessibleValues)
    }
    let spokenValues = allAccessibleValues(cell)
    precondition(!spokenValues.contains("↵") && !spokenValues.contains("⌘2"),
                 "Decorative return/shortcut hints must be hidden from VoiceOver")
}

private extension NSEvent {
    static func modifierFlagsEvent(modifierFlags: ModifierFlags, windowNumber: Int) -> NSEvent? {
        NSEvent.keyEvent(
            with: .flagsChanged, location: .zero, modifierFlags: modifierFlags, timestamp: 0,
            windowNumber: windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
            isARepeat: false, keyCode: UInt16(kVK_Command)
        )
    }
}

private func checkDisplayOptionChanges() {
    _ = NSApplication.shared
    let launcher = Launcher()
    launcher.appearance = LauncherAppearance(theme: .latte, layout: .expanded)
    launcher.refreshing = true
    withDisplayOptions {
        launcher.configurePanel()
        launcher.applications = [Application(name: "Zebra", url: URL(fileURLWithPath: "/Zebra.app"))]
        launcher.updateResults()
        precondition(!launcher.selectionPill.isHidden)
    }
    func rowDrawsSelection() -> Bool {
        !(launcher.table.rowView(atRow: 0, makeIfNecessary: true) as! LauncherResultRow).usesFloatingSelection
    }
    func waitUntil(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return condition()
    }
    withDisplayOptions(contrast: true, reduceMotion: true) {
        let before = launcher.emptyMessage.textColor!
        launcher.displayOptionsChanged()
        precondition(waitUntil { launcher.selectionPill.isHidden && rowDrawsSelection() },
                     "Reduce Motion must keep the selected row highlighted")
        precondition(launcher.emptyMessage.textColor != before, "Increase Contrast must apply without a restart")
    }
    withDisplayOptions {
        launcher.displayOptionsChanged()
        precondition(waitUntil { !launcher.selectionPill.isHidden && !rowDrawsSelection() })
    }
    let settings = ShortcutSettings(update: { _ in true }, updateAppearance: { _ in },
                                    clipboard: ClipboardHistory(defaults: UserDefaults(suiteName: "psst.display.test")!),
                                    updateClipboard: { true })
    withDisplayOptions(reduceTransparency: true) {
        settings.redraw()
        precondition(!settings.opacitySlider.isEnabled && settings.opacityValueLabel.stringValue == "Solid",
                     "Reduce Transparency must disable the opacity slider and show Solid")
    }
    withDisplayOptions(reduceMotion: true) {
        settings.redraw()
        precondition(!settings.selectionSlideSwitch.isEnabled,
                     "Reduce Motion must disable the selection slide switch")
    }
    withDisplayOptions {
        settings.redraw()
        precondition(settings.opacitySlider.isEnabled && settings.selectionSlideSwitch.isEnabled)
    }
    UserDefaults(suiteName: "psst.display.test")?.removePersistentDomain(forName: "psst.display.test")
}

private func checkShortcutFailureIsReported() {
    _ = NSApplication.shared
    let modifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)
    let blocker = GlobalHotKeyManager()
    let launcher = Launcher()
    defer { blocker.unregisterAll(); launcher.hotKeys.unregisterAll() }
    var reports = 0
    launcher.onShortcutUnavailable = { reports += 1 }
    launcher.shortcut = LauncherShortcut(keyCode: UInt32(kVK_F17), modifiers: modifiers, key: "F17")
    precondition(blocker.install() && blocker.registerMain(launcher.shortcut))
    launcher.registerHotKeys()
    precondition(reports == 1 && !launcher.hotKeys.isMainRegistered, "A shortcut that can't be registered must be reported")
    launcher.hotKeys.unregisterAll()
    blocker.unregisterAll()
    launcher.registerHotKeys()
    precondition(reports == 1 && launcher.hotKeys.isMainRegistered)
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
    var modesDuringUpdate: [OptionBits] = []
    let shortcutsSuite = "psst.shortcuts.test"
    let shortcutsDefaults = UserDefaults(suiteName: shortcutsSuite)!
    defer { shortcutsDefaults.removePersistentDomain(forName: shortcutsSuite) }
    let settings = ShortcutSettings(update: { shortcut in
        modesDuringUpdate.append(GetSymbolicHotKeyMode())
        attempts.append(shortcut)
        return manager.registerMain(shortcut)
    }, updateAppearance: { _ in }, clipboard: ClipboardHistory(defaults: shortcutsDefaults), updateClipboard: { true })
    defer { withExtendedLifetime(settings) {} }
    let button = settings.recordButton
    let window = button.window!
    func startRecording() {
        button.performClick(nil)
        precondition(GetSymbolicHotKeyMode() == OptionBits(kHIHotKeyModeAllDisabled))
        precondition(button.accessibilityLabel() == "Cancel shortcut recording")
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
    precondition(button.accessibilityLabel() == "Change global shortcut")
    startRecording()
    settings.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: window))
    precondition(GetSymbolicHotKeyMode() == initialMode)
    startRecording()
    let flags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    sendKey(kVK_F18, flags: flags)
    precondition(attempts == [second] && modesDuringUpdate == [initialMode]
                 && GetSymbolicHotKeyMode() == OptionBits(kHIHotKeyModeAllDisabled))
    manager.unregisterClipboard()
    sendKey(kVK_F18, flags: flags)
    precondition(attempts == [second, second] && modesDuringUpdate == [initialMode, initialMode]
                 && GetSymbolicHotKeyMode() == initialMode)
    precondition(!manager.registerClipboard(second))
    precondition(manager.registerClipboard(first))
    startRecording()
    window.close()
    precondition(GetSymbolicHotKeyMode() == initialMode)

    // Reserved bare Command shortcuts are blocked; simple single-modifier launcher shortcuts stay allowed.
    for (code, key) in [(kVK_ANSI_Q, "Q"), (kVK_ANSI_W, "W"), (kVK_ANSI_C, "C")] {
        precondition(LauncherShortcut(keyCode: UInt32(code), modifiers: UInt32(cmdKey), key: key).isReservedSystemCommand)
    }
    for (code, mods, key) in [(kVK_Space, controlKey, "Space"), (kVK_Space, optionKey, "Space"),
                              (kVK_Space, cmdKey, "Space"), (kVK_Space, controlKey | optionKey, "Space")] {
        let allowed = LauncherShortcut(keyCode: UInt32(code), modifiers: UInt32(mods), key: key)
        precondition(allowed.isValid && !allowed.isReservedSystemCommand)
    }
}

private func checkLauncherChoices() {
    let suite = "psst.choices.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let apps = ["Mail", "Ghostty"].map { Application(name: $0, url: URL(fileURLWithPath: "/Applications/\($0).app")) }
    let mail = LauncherResult.application(apps[0])
    let terminal = LauncherResult.application(apps[1])
    let displays = LauncherResult.systemSetting(SystemSettingPane.available.first { $0.name == "Displays" }!)
    var history = LauncherHistory()
    history.record(mail, for: "mail")
    history.record(mail, for: "mail")
    var choices = LauncherChoices()
    func search(_ query: String) -> [LauncherResult] {
        LauncherResult.search(query, applications: apps, history: history, choices: choices)
    }
    choices.togglePin(terminal.historyKey!)
    choices.togglePin(displays.historyKey!)
    precondition(search("") == [terminal, displays, mail])
    precondition(choices.setAlias(" mail ", for: terminal.historyKey!))
    precondition(!choices.setAlias(String(repeating: "a", count: 41), for: terminal.historyKey!))
    precondition(!choices.setAlias("MAIL", for: displays.historyKey!))
    precondition(search("MaIL").first == terminal, "An explicit alias beats learned choices")
    precondition(choices.setAlias("screen", for: displays.historyKey!))
    precondition(search("screen").first == displays)
    choices.hide(apps[1].url.path)
    PreferencesStore.saveChoices(choices, to: defaults)
    choices = PreferencesStore.loadChoices(from: defaults)
    precondition(search("") == [displays, mail] && !search("ghostty").contains(terminal))
    precondition(search("mail").first == mail)
    choices.hidden.remove(apps[1].url.path)
    precondition(search("mail").first == terminal)
    precondition(choices.setAlias("term", for: terminal.historyKey!))
    precondition(choices.aliasTarget("mail") == nil && search("term").first == terminal)
    precondition(choices.setAlias("", for: terminal.historyKey!))
    precondition(choices.aliasTarget("term") == nil)
    choices.togglePin(displays.historyKey!)
    precondition(search("mail").first == mail && search("") == [mail, terminal])

    let launcher = Launcher()
    launcher.configurePanel()
    launcher.applications = apps
    launcher.choices = choices
    launcher.search.stringValue = "ghostty"
    launcher.updateResults()
    let menu = launcher.actionsMenu()
    precondition(menu.item(withTitle: "Pin to Favorites")?.keyEquivalent == "p")
    precondition(menu.item(withTitle: "Set Alias…") != nil && menu.item(withTitle: "Hide from Search") != nil)
    launcher.activeModifierFlags = .command
    launcher.updateFooterForCurrentState()
    precondition(launcher.closeKey.text == "⌘K" && launcher.closeLabel.stringValue == "Actions")
    launcher.choices.hide(apps[1].url.path)
    launcher.updateResults()
    precondition(launcher.results.isEmpty && launcher.actionsMenu().item(withTitle: "Show Hidden App")?.submenu?.numberOfItems == 1)
}

@main
enum PsstChecks {
    static func main() throws {
        if CommandLine.arguments.contains("--shortcut-self-check") {
            checkGlobalShortcuts()
            checkShortcutFailureIsReported()
            print("Global shortcut registration, conflicts, replacement, and recorder cleanup passed")
        } else if CommandLine.arguments.contains("--clipboard-self-check") {
            // A fixed name: macOS keeps an empty preferences file for every suite ever used.
            let suite = "psst.clipboard.test"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            let board = NSPasteboard.withUniqueName()
            defer {
                board.releaseGlobally()
                defaults.removePersistentDomain(forName: suite)
            }
            let history = ClipboardHistory(defaults: defaults, pasteboard: { board })
            func write(_ text: String, concealed: Bool = false, source: String? = nil) {
                let item = NSPasteboardItem()
                precondition(item.setString(text, forType: .string))
                if let source {
                    precondition(item.setString(source, forType: .init(rawValue: "org.nspasteboard.source")))
                }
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
            let excluded = "test.psst.private"
            history.excludedApps[excluded] = "Private"
            write("Private clip", source: excluded)
            write("Password manager clip", source: "com.apple.Passwords")
            for prefix in ["ghp_", "github_pat_", "glpat-", "npm_", "sk-proj-", "sk_live_", "xoxb-", "Bearer ", "AIza"] {
                write("🔑 \(prefix)" + String(repeating: "a", count: 36))
            }
            write("AKIA" + String(repeating: "A", count: 16))
            write("Example\n-----BEGIN OPENSSH PRIVATE KEY-----\nkey")
            let restored = ClipboardHistory(defaults: defaults)
            precondition(history.entries.isEmpty && restored.entries.isEmpty)
            precondition(restored.excludedApps[excluded] == "Private")
            history.excludedApps.removeValue(forKey: excluded)
            write("An ordinary sk-note", source: excluded)
            precondition(history.entries == ["An ordinary sk-note"])
            history.clear()
            write("First")
            write("Second")
            write("First")
            write("Secret", concealed: true)
            precondition(history.entries == ["First", "Second"])
            precondition(history.copy("Second"))
            history.capture()
            precondition(board.string(forType: .string) == "Second" && history.entries == ["Second", "First"])
            history.remove("First")
            precondition(ClipboardHistory(defaults: defaults).entries == ["Second"])
            for index in 1...51 { write("Clip \(index)") }
            precondition(history.entries.count == 50 && history.entries.first == "Clip 51")
            history.clear()
            precondition(ClipboardHistory(defaults: defaults).entries.isEmpty)
            history.setEnabled(false)
            write("After opt-out")
            precondition(history.entries.isEmpty)

            // Clear on lock, through the real notification centres but with a private name, so no other app reacts.
            let lock = Notification.Name("psst.test.lock.\(UUID().uuidString)")
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("psst-\(UUID().uuidString)/clipboard.json")
            defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
            let locking = ClipboardHistory(defaults: defaults, storageURL: file, pasteboard: { board }, lockNotification: lock)
            func add(_ text: String) {
                board.clearContents()
                board.setString(text, forType: .string)
                locking.capture()
                locking.flushPersistence()
                precondition(locking.entries.contains(text) && FileManager.default.fileExists(atPath: file.path))
            }
            func postLock() {
                DistributedNotificationCenter.default().postNotificationName(lock, object: nil, deliverImmediately: true)
            }
            func wait(_ seconds: Double, until done: () -> Bool = { false }) {
                let end = Date().addingTimeInterval(seconds)
                while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            }
            precondition(!locking.clearsOnLock, "Clear on lock must be off until the user turns it on")
            locking.setEnabled(true)
            defer { locking.stop() }
            add("Kept")
            postLock()
            wait(0.5)
            precondition(locking.entries == ["Kept"], "Locking must keep clips while the option is off")
            locking.clearsOnLock = true
            postLock()
            wait(5) { locking.entries.isEmpty }
            precondition(locking.entries.isEmpty && !FileManager.default.fileExists(atPath: file.path), "Locking must delete every clip")
            locking.capture()
            precondition(locking.entries.isEmpty, "The clip that is still on the clipboard must not come back")
            for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willPowerOffNotification] {
                add("Before \(name.rawValue)")
                NSWorkspace.shared.notificationCenter.post(name: name, object: nil)
                precondition(locking.entries.isEmpty, "\(name.rawValue) must delete every clip")
            }
            add("Saved earlier")
            locking.setEnabled(false)
            postLock()
            wait(5) { locking.entries.isEmpty }
            precondition(locking.entries.isEmpty, "Clips saved before turning history off must be deleted too")
            print("Clipboard opt-in, capture, privacy markers, copy, persistence, removal, and clear on lock checks passed")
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
            var choices = LauncherChoices()
            for (index, app) in apps.prefix(10).enumerated() {
                choices.togglePin(app.url.path)
                precondition(choices.setAlias("quick\(index)", for: app.url.path))
            }
            choices.hide(apps[10].url.path)
            let personalized = queries + ["quick3"]
            for query in personalized { _ = LauncherResult.search(query, applications: apps, history: history, choices: choices) }
            var samples: [Double] = []
            let trials = 50
            for _ in 0..<trials {
                for query in personalized {
                    let start = CFAbsoluteTimeGetCurrent()
                    _ = LauncherResult.search(query, applications: apps, history: history, choices: choices)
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
            try checkUpdateFromMenu()
            try checkOpenAtLogin()
            checkSettingsActivation()
            print("Settings keyboard and accessibility activation checks passed")
        } else if CommandLine.arguments.contains("--self-check") {
            checkLauncherChoices()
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

            // P1: Acronym & digit boundaries
            let vscode = Application(name: "VSCode", url: URL(fileURLWithPath: "/Applications/VSCode.app"))
            let pdfViewer = Application(name: "PDFViewer", url: URL(fileURLWithPath: "/Applications/PDFViewer.app"))
            let logicPro2 = Application(name: "LogicPro2", url: URL(fileURLWithPath: "/Applications/LogicPro2.app"))
            precondition(LauncherResult.application(vscode).rank(for: "code") == 2)
            precondition(LauncherResult.application(vscode).rank(for: "vc") == 3)
            precondition(LauncherResult.application(pdfViewer).rank(for: "pv") == 3)
            precondition(LauncherResult.application(logicPro2).rank(for: "lp2") == 3)

            // P1: 1-transposition typo tolerance (>= 4 chars only)
            let safari = Application(name: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"))
            precondition(LauncherResult.application(safari).rank(for: "safrai") == 6)
            precondition(LauncherResult.application(terminal).rank(for: "temrinal") == 6)
            precondition(LauncherResult.application(safari).rank(for: "asf") == nil)

            // P1: Alternate app names
            let ical = Application(name: "Calendar", url: URL(fileURLWithPath: "/System/Applications/Calendar.app"),
                                   alternateNames: ["iCal"])
            precondition(LauncherResult.search("ical", applications: [ical]).first == .application(ical))

            // P1: Misclick protection, prefix transfer, and frecency decay
            let prefixApp = Application(name: "Mail", url: URL(fileURLWithPath: "/Mail.app"))
            let substringApp = Application(name: "Thermal", url: URL(fileURLWithPath: "/Thermal.app"))
            var misclickHistory = LauncherHistory()
            misclickHistory.record(substringApp, for: "ma")
            precondition(LauncherResult.search("ma", applications: [substringApp, prefixApp], history: misclickHistory)
                .first == .application(prefixApp), "One misclick must not beat a prefix match")

            let slack = Application(name: "Slack", url: URL(fileURLWithPath: "/Slack.app"))
            let slate = Application(name: "Slate", url: URL(fileURLWithPath: "/Slate.app"))
            var prefixHistory = LauncherHistory()
            let now = Date().timeIntervalSince1970
            prefixHistory.record(slack, for: "sl", at: now)
            prefixHistory.record(slack, for: "sl", at: now)
            precondition(LauncherResult.search("sla", applications: [slate, slack], history: prefixHistory)
                .first == .application(slack), "Prefix picks should transfer to longer queries")

            var decayHistory = LauncherHistory()
            let old = now - (60 * 86_400)
            decayHistory.record(slate, for: "sla", at: old)
            decayHistory.record(slate, for: "sla", at: old)
            decayHistory.record(slack, for: "sla", at: now)
            precondition(LauncherResult.search("sla", applications: [slate, slack], history: decayHistory)
                .first == .application(slack), "Recent picks must outweigh stale picks")

            // P1: Pane alias best-rank & matchedAlias subtitle helper
            let wifiPane = LauncherResult.systemSetting(SystemSettingPane.all.first { $0.name == "Wi-Fi" }!)
            precondition(wifiPane.rank(for: "wifi") == 1)
            let appearancePane = LauncherResult.systemSetting(SystemSettingPane.all.first { $0.name == "Appearance" }!)
            precondition(appearancePane.matchedAlias(for: "dark mode") == "Dark Mode")
            precondition(appearancePane.matchedAlias(for: "appearance") == nil)

            // P1: Clipboard snippet windowing & substring-only highlighting
            let longPrefix = String(repeating: "a", count: 260)
            let clipText = longPrefix + " needleValue " + String(repeating: "b", count: 40)
            let clipPreview = LauncherResult.clipboardPreview(for: clipText, query: "needle")
            precondition(clipPreview.hasPrefix("…") && clipPreview.contains("needleValue"))
            let clipResult = LauncherResult.clipboardEntry(clipText)
            let clipHighlights = clipResult.matchedIndices(for: "needle")
            precondition(clipHighlights.count == 6)
            precondition(LauncherResult.clipboardEntry("hello world").matchedIndices(for: "zqx").isEmpty)

            // P1: Direct clipboard Esc closes instead of switching back to apps
            let directLauncher = Launcher()
            directLauncher.configurePanel()
            directLauncher.prepareForPresentation(clipboardMode: true)
            directLauncher.setClipboardMode(true)
            let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: 0, context: nil, characters: "\u{1b}",
                                       charactersIgnoringModifiers: "\u{1b}", isARepeat: false,
                                       keyCode: UInt16(kVK_Escape))!
            precondition(directLauncher.openedDirectlyInClipboard)
            precondition(directLauncher.handlePanelKey(esc))
            precondition(!directLauncher.openedDirectlyInClipboard)
            directLauncher.prepareForPresentation(clipboardMode: true)
            directLauncher.setClipboardMode(false)
            precondition(!directLauncher.openedDirectlyInClipboard, "Leaving clipboard mode must clear direct-open flag")

            // Verify Cmd+W menu item validation on borderless LauncherPanel
            let closeItem = NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
            precondition(directLauncher.panel.validateMenuItem(closeItem), "Cmd+W must be enabled on LauncherPanel")

            // Verify transposition highlighting returns matched indices
            precondition(LauncherResult.application(safari).matchedIndices(for: "safrai").count == 6)

            // Verify compact & expanded result cells have unambiguous layout
            for layout in LauncherLayout.allCases {
                let cell = LauncherResultCell(frame: NSRect(x: 0, y: 0, width: layout.width, height: layout.rowHeight))
                cell.display(name: "Screen Sharing", matchedIndices: [0, 1], location: "macOS · Utilities",
                             icon: nil, tooltip: nil, isRunning: false, shortcutNumber: 1, isSelected: false,
                             appearance: LauncherAppearance(theme: .mocha, layout: layout))
                cell.layoutSubtreeIfNeeded()
                precondition(!cell.hasAmbiguousLayout, "\(layout) LauncherResultCell must not have ambiguous layout")
            }

            // Verify clipboardPreview windows matches visible inside compact rows
            let midClip = String(repeating: "x", count: 60) + "target" + String(repeating: "y", count: 60)
            let midPreview = LauncherResult.clipboardPreview(for: midClip, query: "target")
            precondition(midPreview.hasPrefix("…") && midPreview.contains("target"))

            // Verify ClipboardHistory file storage (0600, backup-excluded, legacy migration, clear)
            let storageSuite = "psst.storage.test"
            let storageDefaults = UserDefaults(suiteName: storageSuite)!
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("psst-clip-\(UUID().uuidString)")
            let storageURL = tempDir.appendingPathComponent("clipboard.json")
            defer {
                storageDefaults.removePersistentDomain(forName: storageSuite)
                try? FileManager.default.removeItem(at: tempDir)
            }
            storageDefaults.set(["LegacyClip"], forKey: "clipboardHistoryEntries")
            let migrated = ClipboardHistory(defaults: storageDefaults, storageURL: storageURL)
            precondition(migrated.entries == ["LegacyClip"])
            precondition(storageDefaults.stringArray(forKey: "clipboardHistoryEntries") == nil,
                         "Legacy entries must be cleared after successful migration")
            let attrs = try FileManager.default.attributesOfItem(atPath: storageURL.path)
            precondition((attrs[.posixPermissions] as? Int) == 0o600, "clipboard.json must be 0600")
            let excludedXattr = getxattr(storageURL.path, "com.apple.metadata:com_apple_backup_excludeItem", nil, 0, 0, 0)
            let isExcluded = (try storageURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
                || excludedXattr > 0
            precondition(isExcluded, "clipboard.json must be excluded from backup")
            migrated.clear()
            precondition(!FileManager.default.fileExists(atPath: storageURL.path), "clear() must delete clipboard.json")

            // Verify strict weak ordering transitivity on mixed decayed/exact scores
            let aApp = Application(name: "Alpha Beta", url: URL(fileURLWithPath: "/Alpha Beta.app"))
            let bApp = Application(name: "AB Prefix", url: URL(fileURLWithPath: "/AB Prefix.app"))
            let cApp = Application(name: "Alpha Gamma Beta", url: URL(fileURLWithPath: "/Alpha Gamma Beta.app"))
            var orderHistory = LauncherHistory()
            orderHistory.record(aApp, for: "ab", at: now)
            orderHistory.record(bApp, for: "ab", at: now - 14 * 86_400)
            orderHistory.record(cApp, for: "ab", at: now - 20 * 86_400)
            orderHistory.record(cApp, for: "ab", at: now - 20 * 86_400)
            let ordered = LauncherResult.search("ab", applications: [aApp, bApp, cApp], history: orderHistory)
            precondition(ordered.contains(.application(aApp)) && ordered.contains(.application(bApp)) && ordered.contains(.application(cApp)))
            let reversed = LauncherResult.search("ab", applications: [cApp, bApp, aApp], history: orderHistory)
            precondition(ordered == reversed, "Search sort must be strictly ordered regardless of input order")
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
            let nested = Application(name: "SteelSeries GG", url: URL(fileURLWithPath: "/Applications/SteelSeries GG/SteelSeries GG.app"))
            precondition(nested.location == "Applications · SteelSeries GG")
            let finder = Application(name: "Finder", url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
            precondition(finder.location == "macOS")
            let coreApp = Application(name: "Keychain Access", url: URL(fileURLWithPath: "/System/Library/CoreServices/Applications/Keychain Access.app"))
            precondition(coreApp.location == "macOS · Applications")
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
            let customSuite = "psst.appearance.test"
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
            try checkApplicationDiscovery()
            try checkLaunching()
            checkSystemThemeColors()
            checkReadability()
            checkVoiceOver()
            checkPillarsFeatures()
            checkDisplayOptionChanges()
            print("Search, discovery, launching, history, shortcut, appearance, window position, and refresh selection checks passed")
        }
    }
}

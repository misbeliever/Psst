import Foundation
import ServiceManagement

/// Opens Psst at sign-in with a small launch agent.
/// SMAppService.mainApp ties the login item to one code signature. Psst's ad-hoc signature changes with every
/// build, so after an update macOS refuses to turn the item on again ("Operation not permitted").
struct LoginItem {
    let plist: URL
    let app: URL
    // The login item earlier versions registered with macOS. Tests replace both.
    var oldStatus: () -> SMAppService.Status = { SMAppService.mainApp.status }
    var removeOld: () throws -> Void = { try SMAppService.mainApp.unregister() }

    init(app: URL, label: String = "local.psst.launcher.login",
         home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        // macOS can run a downloaded app from a random temporary path, which is gone at the next sign-in.
        self.app = app.path.contains("/AppTranslocation/") ? URL(fileURLWithPath: "/Applications/Psst.app") : app
        plist = home.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var current: LoginItem {
        let app = Bundle.main.bundleURL
        return HomebrewInstallation(app: app)?.loginItem ?? LoginItem(app: app)
    }

    private var job: [String: Any] {
        [
            "Label": plist.deletingPathExtension().lastPathComponent,
            "ProgramArguments": ["/usr/bin/open", "-g", app.path],
            "RunAtLoad": true
        ]
    }

    private var appIsInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/Psst").path)
    }

    private var oldIsActive: Bool { oldStatus() == .enabled }
    private var oldIsOn: Bool { [.enabled, .requiresApproval].contains(oldStatus()) }

    var status: SMAppService.Status {
        guard FileManager.default.fileExists(atPath: plist.path) else { return oldIsActive ? .enabled : .notRegistered }
        guard let data = try? Data(contentsOf: plist),
              let saved = try? PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary,
              saved.isEqual(to: job), appIsInstalled
        else { return .notFound }
        return SMAppService.statusForLegacyPlist(at: plist) == .requiresApproval ? .requiresApproval : .enabled
    }

    func enable() throws {
        guard appIsInstalled else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "Move Psst to the Applications folder first."])
        }
        let data = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: plist, options: .atomic)
        // Only one item should open Psst. The new one works even if macOS won't let go of the old one.
        if oldIsOn { try? removeOld() }
    }

    /// Moves a working login item from an earlier version to the launch agent, before an update breaks it.
    func replaceOld() {
        guard !FileManager.default.fileExists(atPath: plist.path), oldStatus() == .enabled else { return }
        try? enable()
    }

    /// When the user signed in to this Mac's desktop.
    static func signInDate() -> Date? {
        setutxent()
        defer { endutxent() }
        var latest: Date?
        while let entry = getutxent()?.pointee {
            guard entry.ut_type == Int16(USER_PROCESS), entry.ut_pid > 0 else { continue }
            let line = withUnsafeBytes(of: entry.ut_line) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            let user = withUnsafeBytes(of: entry.ut_user) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            guard line == "console", user == NSUserName() else { continue }
            let date = Date(timeIntervalSince1970: TimeInterval(entry.ut_tv.tv_sec))
            latest = max(latest ?? date, date)
        }
        return latest
    }

    func disable() throws {
        if FileManager.default.fileExists(atPath: plist.path) { try FileManager.default.removeItem(at: plist) }
        if oldIsOn {
            do { try removeOld() }
            catch where !oldIsActive {}
        }
    }
}

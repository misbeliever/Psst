import Foundation
import ServiceManagement

extension UserDefaults {
    static let psst = (Bundle.main.object(forInfoDictionaryKey: "PsstDefaultsSuite") as? String)
        .flatMap { UserDefaults(suiteName: $0) } ?? .standard
}

// SMAppService.mainApp records the versioned Cellar path, which Homebrew removes on upgrade.
struct HomebrewInstallation {
    let plist: URL
    private let optDirectory: URL
    private var app: URL { optDirectory.appendingPathComponent("psst/libexec/Psst.app") }
    private let installedApp: URL

    init?(app: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let bundle = app.resolvingSymlinksInPath()
        let keg = bundle.deletingLastPathComponent().deletingLastPathComponent()
        let formula = keg.deletingLastPathComponent()
        let cellar = formula.deletingLastPathComponent()
        guard cellar.lastPathComponent == "Cellar", formula.lastPathComponent == "psst",
              bundle.path == keg.appendingPathComponent("libexec/Psst.app").path else { return nil }
        installedApp = bundle
        optDirectory = cellar.deletingLastPathComponent().appendingPathComponent("opt")
        plist = home.appendingPathComponent("Library/LaunchAgents/local.psst.launcher.homebrew.plist")
    }

    // Homebrew removes and recreates the opt symlink, so watch its parent.
    func watchUpgrades(_ restart: @escaping (URL) -> Void) -> DispatchSourceFileSystemObject? {
        let fd = open(optDirectory.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let events = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        // A failed launch re-arms this monitor while opt still points at the failed build.
        var lastTarget = app.resolvingSymlinksInPath().path
        events.setCancelHandler { close(fd) }
        events.setEventHandler {
            let target = app.resolvingSymlinksInPath()
            guard target.path != lastTarget,
                  HomebrewInstallation(app: target)?.optDirectory.path == optDirectory.path else { return }
            lastTarget = target.path
            guard lastTarget != installedApp.path else { return }
            restart(target)
        }
        events.resume()
        return events
    }

    private var job: [String: Any] {
        [
            "Label": plist.deletingPathExtension().lastPathComponent,
            "ProgramArguments": ["/usr/bin/open", "-g", app.path],
            "RunAtLoad": true
        ]
    }

    var status: SMAppService.Status {
        guard FileManager.default.fileExists(atPath: plist.path) else { return .notRegistered }
        guard let data = try? Data(contentsOf: plist),
              let saved = try? PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary,
              saved.isEqual(to: job),
              FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/Psst").path)
        else { return .notFound }
        return SMAppService.statusForLegacyPlist(at: plist) == .requiresApproval ? .requiresApproval : .enabled
    }

    func enable() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: plist, options: .atomic)
    }

    func disable() throws {
        try FileManager.default.removeItem(at: plist)
    }
}

import Foundation

// Homebrew removes the versioned Cellar path on upgrade, so the login item uses the stable opt path.
struct HomebrewInstallation {
    let loginItem: LoginItem
    private let optDirectory: URL
    private var app: URL { optDirectory.appendingPathComponent("psst/libexec/Psst.app") }
    private let installedApp: URL
    var brew: URL { optDirectory.deletingLastPathComponent().appendingPathComponent("bin/brew") }

    /// The version Homebrew has installed since this copy started, if any.
    var upgradedApp: URL? {
        let target = app.resolvingSymlinksInPath()
        guard target.path != installedApp.path,
              HomebrewInstallation(app: target)?.optDirectory.path == optDirectory.path,
              FileManager.default.isExecutableFile(atPath: target.appendingPathComponent("Contents/MacOS/Psst").path)
        else { return nil }
        return target
    }

    init?(app: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let bundle = app.resolvingSymlinksInPath()
        let keg = bundle.deletingLastPathComponent().deletingLastPathComponent()
        let formula = keg.deletingLastPathComponent()
        let cellar = formula.deletingLastPathComponent()
        guard cellar.lastPathComponent == "Cellar", formula.lastPathComponent == "psst",
              bundle.path == keg.appendingPathComponent("libexec/Psst.app").path else { return nil }
        installedApp = bundle
        optDirectory = cellar.deletingLastPathComponent().appendingPathComponent("opt")
        loginItem = LoginItem(app: optDirectory.appendingPathComponent("psst/libexec/Psst.app"),
                              label: "local.psst.launcher.homebrew", home: home)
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
}

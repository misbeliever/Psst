import Foundation
import ServiceManagement

// SMAppService.mainApp records the versioned Cellar path, which Homebrew removes on upgrade.
struct HomebrewLoginItem {
    let plist: URL
    private let app: URL

    init?(app: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let bundle = app.resolvingSymlinksInPath()
        let keg = bundle.deletingLastPathComponent().deletingLastPathComponent()
        let formula = keg.deletingLastPathComponent()
        let cellar = formula.deletingLastPathComponent()
        guard cellar.lastPathComponent == "Cellar", formula.lastPathComponent == "psst",
              bundle.path == keg.appendingPathComponent("libexec/Psst.app").path else { return nil }
        self.app = cellar.deletingLastPathComponent().appendingPathComponent("opt/psst/libexec/Psst.app")
        plist = home.appendingPathComponent("Library/LaunchAgents/local.psst.launcher.homebrew.plist")
    }

    var status: SMAppService.Status {
        guard FileManager.default.fileExists(atPath: plist.path) else { return .notRegistered }
        return SMAppService.statusForLegacyPlist(at: plist) == .requiresApproval ? .requiresApproval : .enabled
    }

    func enable() throws {
        let job: [String: Any] = [
            "Label": plist.deletingPathExtension().lastPathComponent,
            "ProgramArguments": ["/usr/bin/open", "-g", app.path],
            "RunAtLoad": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: plist, options: .withoutOverwriting)
    }

    func disable() throws {
        try FileManager.default.removeItem(at: plist)
    }
}

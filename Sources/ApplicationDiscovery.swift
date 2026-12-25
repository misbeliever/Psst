import AppKit

struct Application: Equatable {
    let name: String
    let url: URL
    // The real bundle behind symlinks such as /Applications/Safari.app. Running apps are matched on this.
    let resolvedURL: URL
    let indexedName: LauncherResult.IndexedText

    init(name: String, url: URL) {
        self.name = name
        self.url = url
        resolvedURL = url.resolvingSymlinksInPath()
        indexedName = LauncherResult.IndexedText(name)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.name == rhs.name && lhs.url == rhs.url && lhs.resolvedURL == rhs.resolvedURL
    }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    static func installed() -> [Application] {
        // shortcut: standard application folders and running apps, use Spotlight if custom install locations matter
        let home = FileManager.default.homeDirectoryForCurrentUser
        let directories = ["/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
                           home.appendingPathComponent("Applications").path].map { URL(fileURLWithPath: $0) }
        // Safari is a hidden link in /Applications, so the folder scan skips it.
        let extras = ["/Applications/Safari.app", "/System/Library/CoreServices/Finder.app"]
            .map { URL(fileURLWithPath: $0) }
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }.compactMap(\.bundleURL)
        return find(in: directories, extras: extras, running: running)
    }

    static func find(in directories: [URL], extras: [URL], running: [URL]) -> [Application] {
        let manager = FileManager.default
        var urls = extras
        for directory in directories {
            guard let folders = manager.enumerator(at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                                                   options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in folders where url.pathExtension.lowercased() == "app" {
                // On a symlink, skipDescendants() would skip the next folder instead.
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { folders.skipDescendants() }
                urls.append(url)
            }
        }
        // A deleted app can keep running, and a trashed one can still report its path.
        urls += running.filter { !$0.pathComponents.contains(".Trash") }

        var seen: Set<URL> = [Bundle.main.bundleURL.resolvingSymlinksInPath()]
        return urls.compactMap { url -> Application? in
            let url = url.standardizedFileURL
            guard manager.fileExists(atPath: url.path), seen.insert(url.resolvingSymlinksInPath()).inserted else { return nil }
            let name = manager.displayName(atPath: url.path)
            return Application(name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, url: url)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var location: String {
        let folder = url.deletingLastPathComponent()
        let path = folder.path
        if path == "/Applications" { return "Applications" }
        if path.hasPrefix("/Applications/") { return "Applications · \(folder.lastPathComponent)" }
        if path == "/System/Applications" { return "macOS · Applications" }
        if path.hasPrefix("/System/Applications/") { return "macOS · \(folder.lastPathComponent)" }
        if path == "/System/Library/CoreServices" { return "macOS" }
        if path.hasPrefix("/System/Library/CoreServices/") { return "macOS · \(folder.lastPathComponent)" }
        let abbreviated = (path as NSString).abbreviatingWithTildeInPath
        if abbreviated.hasPrefix("~/Applications/") { return "~/Applications · \(folder.lastPathComponent)" }
        return abbreviated
    }
}

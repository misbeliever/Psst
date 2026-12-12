import AppKit

struct Application: Equatable {
    let name: String
    let url: URL
    let indexedName: LauncherResult.IndexedText

    init(name: String, url: URL) {
        self.name = name
        self.url = url
        indexedName = LauncherResult.IndexedText(name)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.name == rhs.name && lhs.url == rhs.url
    }

    static func installed() -> [Application] {
        let manager = FileManager.default
        // shortcut: standard application folders and running apps, use Spotlight if custom install locations matter
        let directories = ["/Applications", "/System/Applications", "/System/Library/CoreServices",
                           manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        var urls = Set<URL>()
        for directory in directories {
            guard let folders = manager.enumerator(at: URL(fileURLWithPath: directory),
                                             includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in folders {
                guard url.pathExtension.lowercased() == "app" else { continue }
                if directory.hasSuffix("CoreServices"), url.lastPathComponent != "Finder.app" { continue }
                folders.skipDescendants()
                urls.insert(url.standardizedFileURL)
            }
        }
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }.compactMap(\.bundleURL)
        urls.formUnion(running.map(\.standardizedFileURL))
        return urls.filter { $0 != Bundle.main.bundleURL.standardizedFileURL }.map { url in
            let name = manager.displayName(atPath: url.path)
            return Application(name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, url: url)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var location: String {
        let folder = url.deletingLastPathComponent()
        if folder.path == "/Applications" { return "Applications" }
        if folder.path == "/System/Applications" { return "macOS · Applications" }
        if folder.path.hasPrefix("/System/Applications/") { return "macOS · \(folder.lastPathComponent)" }
        return (folder.path as NSString).abbreviatingWithTildeInPath
    }
}

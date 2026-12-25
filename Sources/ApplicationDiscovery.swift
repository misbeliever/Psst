import AppKit

struct Application: Equatable {
    let name: String
    let url: URL
    // The real bundle behind symlinks such as /Applications/Safari.app. Running apps are matched on this.
    let resolvedURL: URL
    let alternateNames: [String]
    let indexedName: LauncherResult.IndexedText
    let indexedAlternates: [LauncherResult.IndexedText]

    init(name: String, url: URL, alternateNames: [String] = []) {
        self.name = name
        self.url = url
        resolvedURL = url.resolvingSymlinksInPath()
        self.alternateNames = alternateNames
        indexedName = LauncherResult.IndexedText(name)
        indexedAlternates = alternateNames.map(LauncherResult.IndexedText.init)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.name == rhs.name && lhs.url == rhs.url && lhs.resolvedURL == rhs.resolvedURL
            && lhs.alternateNames == rhs.alternateNames
    }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    static func alternateNames(for appURL: URL, displayName: String) -> [String] {
        var candidates: [String] = []
        if let info = NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist")) {
            if let alternates = info["CFBundleAlternateNames"] as? [String] {
                candidates.append(contentsOf: alternates)
            }
            if let display = info["CFBundleDisplayName"] as? String {
                candidates.append(display)
            }
            if let bundleName = info["CFBundleName"] as? String {
                candidates.append(bundleName)
            }
        }
        candidates.append(appURL.deletingPathExtension().lastPathComponent)

        var seen: Set<String> = [displayName.lowercased()]
        var result: [String] = []
        for candidate in candidates {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed.lowercased()).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    static func installed() -> [Application] {
        // shortcut: standard application folders and running apps, use Spotlight if custom install locations matter
        let home = FileManager.default.homeDirectoryForCurrentUser
        var directories = ["/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
                           home.appendingPathComponent("Applications").path].map { URL(fileURLWithPath: $0) }
        let xcodeTools = URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Applications")
        if FileManager.default.fileExists(atPath: xcodeTools.path) {
            directories.append(xcodeTools)
        }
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
            for case let url as URL in folders {
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
                if url.pathExtension.lowercased() == "app" {
                    // On a symlink, skipDescendants() would skip the next folder instead.
                    if isDir { folders.skipDescendants() }
                    urls.append(url)
                } else if isDir && folders.level >= 2 {
                    folders.skipDescendants()
                }
            }
        }
        // A deleted app can keep running, and a trashed one can still report its path.
        urls += running.filter { !$0.pathComponents.contains(".Trash") }

        var seen: Set<URL> = [Bundle.main.bundleURL.resolvingSymlinksInPath()]
        return urls.compactMap { url -> Application? in
            let url = url.standardizedFileURL
            guard manager.fileExists(atPath: url.path), seen.insert(url.resolvingSymlinksInPath()).inserted else { return nil }
            let rawName = manager.displayName(atPath: url.path)
            let name = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
            return Application(name: name, url: url, alternateNames: Self.alternateNames(for: url, displayName: name))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var location: String {
        let folder = url.deletingLastPathComponent()
        let path = folder.path
        if path == "/Applications" { return "Applications" }
        if path == "/Applications/Xcode.app/Contents/Applications" { return "Xcode · Tools" }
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

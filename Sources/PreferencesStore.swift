import Foundation

extension UserDefaults {
    // Always use .psst, never .standard: Cask and Formula builds share one preferences domain.
    static let psst = (Bundle.main.object(forInfoDictionaryKey: "PsstDefaultsSuite") as? String)
        .flatMap { UserDefaults(suiteName: $0) } ?? .standard
}

enum PreferencesStore {
    static let shortcutKey = "launcherShortcut"
    static let historyKey = "launcherHistory"
    static let positionKey = "launcherTopLeft"

    static func loadShortcut(from defaults: UserDefaults = .psst) -> LauncherShortcut {
        defaults.data(forKey: shortcutKey)
            .flatMap { try? JSONDecoder().decode(LauncherShortcut.self, from: $0) }
            .flatMap { $0.isValid && !$0.isReservedSystemCommand ? $0 : nil } ?? .standard
    }

    static func saveShortcut(_ shortcut: LauncherShortcut, to defaults: UserDefaults = .psst) -> Bool {
        guard let data = try? JSONEncoder().encode(shortcut) else { return false }
        defaults.set(data, forKey: shortcutKey)
        return true
    }

    static func loadHistory(from defaults: UserDefaults = .psst) -> LauncherHistory {
        defaults.data(forKey: historyKey)
            .flatMap { try? JSONDecoder().decode(LauncherHistory.self, from: $0) } ?? LauncherHistory()
    }

    static func saveHistory(_ history: LauncherHistory, to defaults: UserDefaults = .psst) {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: historyKey)
    }

    static func loadTopLeft(from defaults: UserDefaults = .psst) -> NSPoint? {
        guard let saved = defaults.array(forKey: positionKey) as? [Double],
              saved.count == 2, saved.allSatisfy(\.isFinite) else { return nil }
        return NSPoint(x: saved[0], y: saved[1])
    }

    static func saveTopLeft(_ origin: NSPoint, to defaults: UserDefaults = .psst) {
        defaults.set([Double(origin.x), Double(origin.y)], forKey: positionKey)
    }
}

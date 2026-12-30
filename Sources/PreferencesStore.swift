import Foundation

// Explicit choices stay separate from the rolling list of learned searches.
struct LauncherChoices: Codable {
    var pins: [String] = []
    var hidden: Set<String> = []
    private(set) var aliases: [String: String] = [:]
    private var targets: [String: String] = [:]

    private enum CodingKeys: CodingKey { case pins, hidden, aliases }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        pins = try values.decode([String].self, forKey: .pins)
        hidden = try values.decode(Set<String>.self, forKey: .hidden)
        for (key, value) in try values.decode([String: String].self, forKey: .aliases) {
            _ = setAlias(value, for: key)
        }
    }

    mutating func togglePin(_ key: String) {
        if let index = pins.firstIndex(of: key) { pins.remove(at: index) }
        else { pins.append(key) }
    }

    mutating func hide(_ path: String) {
        hidden.insert(path)
        pins.removeAll { $0 == path }
    }

    func aliasTarget(_ query: String) -> String? {
        targets.isEmpty ? nil : targets[LauncherHistory.queryKey(query)]
    }

    mutating func setAlias(_ text: String, for key: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count <= 40, value.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        if let owner = aliasTarget(value), owner != key { return false }
        if let old = aliases.removeValue(forKey: key) {
            targets.removeValue(forKey: LauncherHistory.queryKey(old))
        }
        if !value.isEmpty {
            aliases[key] = value
            targets[LauncherHistory.queryKey(value)] = key
        }
        return true
    }
}

extension UserDefaults {
    // Always use .psst, never .standard: Cask and Formula builds share one preferences domain.
    static let psst = (Bundle.main.object(forInfoDictionaryKey: "PsstDefaultsSuite") as? String)
        .flatMap { UserDefaults(suiteName: $0) } ?? .standard
}

enum PreferencesStore {
    private static let choicesKey = "launcherChoices"

    static func loadChoices(from defaults: UserDefaults = .psst) -> LauncherChoices {
        defaults.data(forKey: choicesKey).flatMap { try? JSONDecoder().decode(LauncherChoices.self, from: $0) } ?? .init()
    }

    static func saveChoices(_ choices: LauncherChoices, to defaults: UserDefaults = .psst) {
        guard let data = try? JSONEncoder().encode(choices) else { return }
        defaults.set(data, forKey: choicesKey)
    }

    static let shortcutKey = "launcherShortcut"
    static let historyKey = "launcherHistory"
    static let positionKey = "launcherTopLeft"
    static let firstLaunchKey = "hasShownFirstLaunch"
    private static let ioQueue = DispatchQueue(label: "com.psst.preferences.io", qos: .utility)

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
        if defaults === UserDefaults.psst {
            ioQueue.async {
                guard let data = try? JSONEncoder().encode(history) else { return }
                defaults.set(data, forKey: historyKey)
            }
        } else {
            guard let data = try? JSONEncoder().encode(history) else { return }
            defaults.set(data, forKey: historyKey)
        }
    }

    static func flush() {
        ioQueue.sync {}
    }

    static func hasShownFirstLaunch(in defaults: UserDefaults = .psst) -> Bool {
        defaults.bool(forKey: firstLaunchKey)
    }

    static func markFirstLaunchShown(in defaults: UserDefaults = .psst) {
        defaults.set(true, forKey: firstLaunchKey)
    }

    static func loadTopLeft(from defaults: UserDefaults = .psst) -> NSPoint? {
        guard let saved = defaults.array(forKey: positionKey) as? [Double],
              saved.count == 2, saved.allSatisfy(\.isFinite) else { return nil }
        return NSPoint(x: saved[0], y: saved[1])
    }

    static func saveTopLeft(_ origin: NSPoint, to defaults: UserDefaults = .psst) {
        defaults.set([Double(origin.x), Double(origin.y)], forKey: positionKey)
    }

    static func clearTopLeft(in defaults: UserDefaults = .psst) {
        defaults.removeObject(forKey: positionKey)
    }
}

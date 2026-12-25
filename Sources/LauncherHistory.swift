import Foundation

struct LauncherHistory: Codable {
    private struct Pick: Codable {
        let query: String
        let path: String
        let timestamp: TimeInterval?
    }

    private var picks: [Pick] = []

    // Only app picks are file paths, and only apps are listed by recency.
    var hasRecentApplications: Bool { picks.contains { $0.path.hasPrefix("/") } }

    mutating func record(_ app: Application, for query: String, at timestamp: TimeInterval = Date().timeIntervalSince1970) {
        record(.application(app), for: query, at: timestamp)
    }

    mutating func record(_ result: LauncherResult, for query: String, at timestamp: TimeInterval = Date().timeIntervalSince1970) {
        guard let key = result.historyKey else { return }
        picks.append(Pick(query: Self.queryKey(query), path: key, timestamp: timestamp))
        if picks.count > 400 { picks.removeFirst(picks.count - 400) }
    }

    var recencyByPath: [String: Int] {
        var recency: [String: Int] = [:]
        for (index, pick) in picks.enumerated() { recency[pick.path] = index }
        return recency
    }

    func preferences(for query: String, now: TimeInterval = Date().timeIntervalSince1970)
        -> (scores: [String: Double], exactCounts: [String: Int], preferredPath: String?) {
        guard !picks.isEmpty else { return ([:], [:], nil) }
        let key = Self.queryKey(query)
        var scores: [String: Double] = [:]
        var exactCounts: [String: Int] = [:]
        var lastPath: String?
        var preferredPath: String?
        for pick in picks {
            let weight: Double
            if pick.query == key {
                weight = 1.0
                exactCounts[pick.path, default: 0] += 1
                // Only the two most recent choices for this query can override an exact match.
                preferredPath = lastPath == pick.path ? pick.path : nil
                lastPath = pick.path
            } else if !key.isEmpty, !pick.query.isEmpty, key.hasPrefix(pick.query) {
                weight = 0.35
            } else {
                continue
            }
            let ageDays = max(0, (now - (pick.timestamp ?? now)) / 86_400)
            let decay = pow(0.5, ageDays / 14.0)
            scores[pick.path, default: 0] += weight * decay
        }
        return (scores, exactCounts, preferredPath)
    }

    private static func queryKey(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

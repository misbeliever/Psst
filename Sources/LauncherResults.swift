import AppKit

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

enum LauncherResult: Equatable {
    case application(Application)
    case systemSetting(SystemSettingPane)
    case settings
    case clipboardHistory
    case clipboardEntry(String)

    var name: String {
        switch self {
        case let .application(app): app.name
        case let .systemSetting(pane): pane.name
        case .settings: "Psst Settings"
        case .clipboardHistory: "Clipboard History"
        case let .clipboardEntry(text): String(text.prefix(240)).components(separatedBy: .newlines).joined(separator: " ")
        }
    }

    // Stored in LauncherHistory's "path" field. App keys stay plain paths so saved history still applies.
    var historyKey: String? {
        switch self {
        case let .application(app): app.url.path
        case let .systemSetting(pane): pane.url.absoluteString
        case .settings: "psst:settings"
        case .clipboardHistory: "psst:clipboard"
        case .clipboardEntry: nil
        }
    }

    private var appPath: String? {
        guard case let .application(app) = self else { return nil }
        return app.url.path
    }

    func hasSameIdentity(as other: Self) -> Bool {
        if let appPath { return appPath == other.appPath }
        return self == other
    }

    static func search(_ query: String, applications: [Application], history: LauncherHistory = .init()) -> [Self] {
        if query.isEmpty {
            let recency = history.recencyByPath
            guard !recency.isEmpty else { return applications.map(Self.application) }
            return applications.map { (app: $0, lastPick: recency[$0.url.path, default: -1]) }
                .sorted { $0.lastPick > $1.lastPick }
                .map { .application($0.app) }
        }
        guard let compiled = CompiledQuery(query) else { return [] }
        let preferences = history.preferences(for: query)
        var matches: [(result: Self, rank: Int, score: Double, exactPicks: Int)] = []
        matches.reserveCapacity(16)

        func add(_ result: Self, rank: Int) {
            guard !preferences.scores.isEmpty, let key = result.historyKey else {
                matches.append((result, rank, 0, 0))
                return
            }
            let effectiveRank = preferences.preferredPath == key ? -1 : rank
            matches.append((result, effectiveRank, preferences.scores[key] ?? 0, preferences.exactCounts[key] ?? 0))
        }

        for app in applications {
            if let rank = Self.rank(application: app, query: compiled) {
                add(.application(app), rank: rank)
            }
        }
        if let rank = Self.rank(indexed: Self.settingsIndexedName, query: compiled) {
            add(.settings, rank: rank)
        }
        if let rank = Self.rank(indexed: Self.clipboardIndexedName, query: compiled) {
            add(.clipboardHistory, rank: rank)
        }
        for entry in Self.indexedPanes {
            if let rank = Self.rank(pane: entry, query: compiled) {
                add(.systemSetting(entry.pane), rank: rank)
            }
        }

        matches.sort {
            if $0.rank <= 0 || $1.rank <= 0 { return $0.rank < $1.rank }
            let strong0 = $0.exactPicks >= 2 || $0.score >= 1.5
            let strong1 = $1.exactPicks >= 2 || $1.score >= 1.5
            if $0.rank == 1, $1.rank >= 2, !strong1 { return true }
            if $1.rank == 1, $0.rank >= 2, !strong0 { return false }
            if abs($0.score - $1.score) > 0.001 { return $0.score > $1.score }
            return $0.rank < $1.rank
        }
        return matches.map(\.result)
    }

    func rank(for query: String) -> Int? {
        guard let compiled = CompiledQuery(query) else { return nil }
        switch self {
        case let .systemSetting(pane):
            return Self.rank(pane: IndexedPane(pane), query: compiled)
        case let .application(app):
            return Self.rank(application: app, query: compiled)
        default:
            guard name.utf8.count >= compiled.compactASCII.count else { return nil }
            return Self.rank(indexed: IndexedText(name), query: compiled)
        }
    }

    func matchedAlias(for query: String) -> String? {
        guard case let .systemSetting(pane) = self, let compiled = CompiledQuery(query) else { return nil }
        let nameRank = Self.rank(indexed: IndexedText(pane.name), query: compiled)
        var best: (alias: String, rank: Int)?
        for alias in pane.aliases {
            guard let rawRank = Self.rank(indexed: IndexedText(alias), query: compiled), rawRank <= 2 else { continue }
            let mapped = rawRank == 0 ? 1 : 4
            if best == nil || mapped < best!.rank {
                best = (alias, mapped)
            }
        }
        guard let best else { return nil }
        if let nameRank, nameRank <= best.rank { return nil }
        return best.alias
    }

    static func clipboardPreview(for text: String, query: String = "") -> String {
        let collapsed = text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty,
           let range = collapsed.range(of: trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive]) {
            let startOffset = collapsed.distance(from: collapsed.startIndex, to: range.lowerBound)
            if startOffset > 180 {
                let windowOffset = max(0, startOffset - 40)
                let sliceStart = collapsed.index(collapsed.startIndex, offsetBy: windowOffset)
                let sliceEnd = collapsed.index(sliceStart, offsetBy: 239, limitedBy: collapsed.endIndex) ?? collapsed.endIndex
                return "…" + String(collapsed[sliceStart..<sliceEnd])
            }
        }
        return String(collapsed.prefix(240))
    }

    private struct CompiledQuery {
        let isASCII: Bool
        let asciiBytes: [UInt8]
        let compactASCII: [UInt8]
        let asciiCharMask: UInt64
        let chars: [Character]
        let compactChars: [Character]

        init?(_ raw: String) {
            // Fast ASCII check on trimmed slice
            var start = raw.startIndex
            var end = raw.endIndex
            while start < end, raw[start].isWhitespace { start = raw.index(after: start) }
            while end > start, raw[raw.index(before: end)].isWhitespace { end = raw.index(before: end) }
            guard start < end else { return nil }

            let trimmed = raw[start..<end]
            var pureASCII = true
            var bytes: [UInt8] = []
            var compact: [UInt8] = []
            var mask: UInt64 = 0
            bytes.reserveCapacity(trimmed.utf8.count)
            compact.reserveCapacity(trimmed.utf8.count)

            for b in trimmed.utf8 {
                if b >= 128 {
                    pureASCII = false
                    break
                }
                let lower = LauncherResult.lowerASCII(b)
                bytes.append(lower)
                if lower != 32 && lower != 9 && lower != 10 && lower != 13 {
                    compact.append(lower)
                    mask |= LauncherResult.asciiBit(lower)
                }
            }

            if pureASCII {
                self.isASCII = true
                self.asciiBytes = bytes
                self.compactASCII = compact
                self.asciiCharMask = mask
                self.chars = []
                self.compactChars = []
            } else {
                let folded = String(trimmed).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                guard !folded.isEmpty else { return nil }
                let queryChars = Array(folded)
                self.isASCII = false
                self.asciiBytes = []
                self.compactASCII = []
                self.asciiCharMask = 0
                self.chars = queryChars
                self.compactChars = queryChars.filter { !$0.isWhitespace }
            }
        }
    }

    enum IndexedText {
        case ascii(bytes: [UInt8], mask: UInt64)
        case unicode([Token])

        init(_ text: String) {
            if let mask = LauncherResult.asciiMask(text.utf8) {
                self = .ascii(bytes: Array(text.utf8), mask: mask)
            } else {
                self = .unicode(LauncherResult.tokens(for: text))
            }
        }
    }

    private struct IndexedPane {
        let pane: SystemSettingPane
        let name: IndexedText
        let aliases: [IndexedText]

        init(_ pane: SystemSettingPane) {
            self.pane = pane
            name = IndexedText(pane.name)
            aliases = pane.aliases.map(IndexedText.init)
        }
    }

    private static let settingsIndexedName = IndexedText("Psst Settings")
    private static let clipboardIndexedName = IndexedText("Clipboard History")
    private static let indexedPanes = SystemSettingPane.available.map(IndexedPane.init)

    private static func lowerASCII(_ byte: UInt8) -> UInt8 {
        (65...90).contains(byte) ? byte | 32 : byte
    }

    private static func isWordStart(_ bytes: [UInt8], at index: Int) -> Bool {
        guard index > 0 else { return true }
        let previous = bytes[index - 1]
        let current = bytes[index]
        switch previous {
        case 97...122:
            return (65...90).contains(current) || (48...57).contains(current)
        case 65...90:
            return ((65...90).contains(current) && index + 1 < bytes.count && (97...122).contains(bytes[index + 1]))
                || (48...57).contains(current)
        case 48...57:
            return (97...122).contains(lowerASCII(current))
        default:
            return true
        }
    }

    // Reject missing letters and digits before scanning for a match. Non-ASCII needs folding.
    private static func asciiMask(_ bytes: String.UTF8View) -> UInt64? {
        var mask: UInt64 = 0
        for byte in bytes {
            guard byte < 128 else { return nil }
            mask |= asciiBit(lowerASCII(byte))
        }
        return mask
    }

    @inline(__always)
    private static func asciiBit(_ lowerByte: UInt8) -> UInt64 {
        if lowerByte >= 97 && lowerByte <= 122 {
            return UInt64(1) << UInt64(lowerByte - 97)
        }
        if lowerByte >= 48 && lowerByte <= 57 {
            return UInt64(1) << UInt64(26 + (lowerByte - 48))
        }
        return 0
    }

    private static func rank(application app: Application, query: CompiledQuery) -> Int? {
        var best = app.name.utf8.count >= query.compactASCII.count
            ? rank(indexed: app.indexedName, query: query)
            : nil
        for alt in app.indexedAlternates {
            guard let rawRank = rank(indexed: alt, query: query), rawRank <= 2 else { continue }
            let mapped = rawRank == 0 ? 1 : 4
            best = min(best ?? mapped, mapped)
        }
        return best
    }

    private static func rank(pane: IndexedPane, query: CompiledQuery) -> Int? {
        var best = rank(indexed: pane.name, query: query)
        for alias in pane.aliases {
            guard let rawRank = rank(indexed: alias, query: query), rawRank <= 2 else { continue }
            let mapped = rawRank == 0 ? 1 : 4
            best = min(best ?? mapped, mapped)
        }
        return best
    }

    private static func rank(indexed: IndexedText, query: CompiledQuery) -> Int? {
        switch indexed {
        case let .unicode(tokens):
            return rankUnicode(tokens: tokens, query: query)
        case let .ascii(bytes, mask):
            guard mask & query.asciiCharMask == query.asciiCharMask else { return nil }
            if query.isASCII { return rankASCII(bytes, query: query) }
            let tokens = bytes.indices.map { index in
                Token(char: Character(UnicodeScalar(lowerASCII(bytes[index]))),
                      isWordStart: isWordStart(bytes, at: index), sourceIndex: index)
            }
            return rankUnicode(tokens: tokens, query: query)
        }
    }

    private static func rankASCII(_ bytes: [UInt8], query: CompiledQuery) -> Int? {
        let pattern = query.asciiBytes
        var hasSubstring = false
        if pattern.count <= bytes.count {
            for start in 0...(bytes.count - pattern.count) where lowerASCII(bytes[start]) == pattern[0] {
                var offset = 1
                while offset < pattern.count, lowerASCII(bytes[start + offset]) == pattern[offset] {
                    offset += 1
                }
                guard offset == pattern.count else { continue }
                if start == 0 { return bytes.count == pattern.count ? 0 : 1 }
                if isWordStart(bytes, at: start) { return 2 }
                hasSubstring = true
            }
        }

        let compact = query.compactASCII
        if matchesWordBoundariesASCII(compact, in: bytes) { return 3 }
        if hasSubstring { return 4 }
        guard compact.count >= 3 else { return nil }
        var matched = 0
        for byte in bytes where lowerASCII(byte) == compact[matched] {
            matched += 1
            if matched == compact.count { return 5 }
        }
        if matchesTranspositionASCII(bytes, query: pattern) { return 6 }
        return nil
    }

    private static func matchesTranspositionASCII(_ bytes: [UInt8], query: [UInt8]) -> Bool {
        guard query.count >= 4, query.count <= bytes.count else { return false }
        let limit = bytes.count - query.count
        for start in 0...limit where start == 0 || isWordStart(bytes, at: start) {
            var swaps = 0
            var i = 0
            var valid = true
            while i < query.count {
                let b = lowerASCII(bytes[start + i])
                if b == query[i] {
                    i += 1
                    continue
                }
                if swaps == 0, i + 1 < query.count,
                   b == query[i + 1],
                   lowerASCII(bytes[start + i + 1]) == query[i],
                   query[i] != query[i + 1] {
                    swaps = 1
                    i += 2
                    continue
                }
                valid = false
                break
            }
            if valid && swaps == 1 { return true }
        }
        return false
    }

    private static func matchesWordBoundariesASCII(_ query: [UInt8], in bytes: [UInt8]) -> Bool {
        guard (1...64).contains(query.count) else { return false }
        let target = UInt64(1) << (query.count - 1)
        // Each bit represents a matched prefix. Only word starts can resume after a gap.
        var seen: UInt64 = 0
        var previous: UInt64 = 0
        for index in bytes.indices {
            let byte = lowerASCII(bytes[index])
            let start = isWordStart(bytes, at: index)
            var candidates = start ? (seen << 1) | 1 : previous << 1
            var next: UInt64 = 0
            while candidates != 0 {
                let position = candidates.trailingZeroBitCount
                if byte == query[position] { next |= UInt64(1) << position }
                candidates &= candidates - 1
            }
            if next & target != 0 { return true }
            seen |= next
            previous = next
        }
        return false
    }

    private static func rankUnicode(tokens: [Token], query: CompiledQuery) -> Int? {
        let queryChars = query.isASCII ? query.asciiBytes.map { Character(UnicodeScalar($0)) } : query.chars
        let compactQuery = query.isASCII ? query.compactASCII.map { Character(UnicodeScalar($0)) } : query.compactChars

        if let index = Self.substringIndex(of: queryChars, in: tokens) {
            if index == 0 { return tokens.count == queryChars.count ? 0 : 1 }
            if Self.substringIndex(of: queryChars, in: tokens, wordStartOnly: true) != nil { return 2 }
            if !compactQuery.isEmpty, Self.matchesWordBoundaries(compactQuery, in: tokens) { return 3 }
            return 4
        }
        guard !compactQuery.isEmpty else { return nil }
        if Self.matchesWordBoundaries(compactQuery, in: tokens) { return 3 }
        if compactQuery.count >= 3, Self.matchesSubsequence(compactQuery, in: tokens) { return 5 }
        if Self.matchesTranspositionUnicode(queryChars, in: tokens) { return 6 }
        return nil
    }

    private static func matchesTranspositionUnicode(_ query: [Character], in tokens: [Token]) -> Bool {
        guard query.count >= 4, query.count <= tokens.count else { return false }
        let limit = tokens.count - query.count
        for start in 0...limit where start == 0 || tokens[start].isWordStart {
            var swaps = 0
            var i = 0
            var valid = true
            while i < query.count {
                if tokens[start + i].char == query[i] {
                    i += 1
                    continue
                }
                if swaps == 0, i + 1 < query.count,
                   tokens[start + i].char == query[i + 1],
                   tokens[start + i + 1].char == query[i],
                   query[i] != query[i + 1] {
                    swaps = 1
                    i += 2
                    continue
                }
                valid = false
                break
            }
            if valid && swaps == 1 { return true }
        }
        return false
    }

    struct Token {
        let char: Character
        let isWordStart: Bool
        let sourceIndex: Int
    }

    func matchedIndices(for query: String) -> [Int] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let foldedQuery = trimmedQuery.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard !foldedQuery.isEmpty else { return [] }
        if case let .clipboardEntry(text) = self {
            let preview = Self.clipboardPreview(for: text, query: trimmedQuery)
            let tokens = Self.tokens(for: preview)
            let queryChars = Array(foldedQuery)
            guard let index = Self.substringIndex(of: queryChars, in: tokens) else { return [] }
            return (index..<(index + queryChars.count)).map { tokens[$0].sourceIndex }
        }
        let queryChars = Array(foldedQuery)
        let tokens = Self.tokens(for: name)
        let compactQuery = queryChars.filter { !$0.isWhitespace }

        if let index = Self.substringIndex(of: queryChars, in: tokens) {
            if index == 0 {
                return (0..<queryChars.count).map { tokens[$0].sourceIndex }
            }
            if let wordStart = Self.substringIndex(of: queryChars, in: tokens, wordStartOnly: true) {
                return (wordStart..<(wordStart + queryChars.count)).map { tokens[$0].sourceIndex }
            }
            if !compactQuery.isEmpty, let boundary = Self.wordBoundaryIndices(compactQuery, in: tokens) {
                return boundary.map { tokens[$0].sourceIndex }
            }
            return (index..<(index + queryChars.count)).map { tokens[$0].sourceIndex }
        }
        guard !compactQuery.isEmpty else { return [] }
        if let boundary = Self.wordBoundaryIndices(compactQuery, in: tokens) {
            return boundary.map { tokens[$0].sourceIndex }
        }
        if compactQuery.count >= 3, let subseq = Self.subsequenceIndices(compactQuery, in: tokens) {
            return subseq.map { tokens[$0].sourceIndex }
        }
        return []
    }

    private static func tokens(for text: String) -> [Token] {
        var result: [Token] = []
        let chars = Array(text)
        result.reserveCapacity(chars.count)
        for sourceIndex in chars.indices {
            let character = chars[sourceIndex]
            let isWordStart: Bool
            if sourceIndex > 0 {
                let previous = chars[sourceIndex - 1]
                let prevAlnum = previous.isLetter || previous.isNumber
                let nextIsLower = sourceIndex + 1 < chars.count && chars[sourceIndex + 1].isLowercase
                isWordStart = !prevAlnum
                    || (previous.isLowercase && character.isUppercase)
                    || (previous.isUppercase && character.isUppercase && nextIsLower)
                    || (previous.isLetter && character.isNumber)
                    || (previous.isNumber && character.isLetter)
            } else {
                isWordStart = true
            }
            let folded = String(character).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            for (offset, foldedChar) in folded.enumerated() {
                result.append(Token(char: foldedChar, isWordStart: offset == 0 && isWordStart, sourceIndex: sourceIndex))
            }
        }
        return result
    }

    private static func substringIndex(of query: [Character], in tokens: [Token],
                                       wordStartOnly: Bool = false) -> Int? {
        guard query.count <= tokens.count else { return nil }
        let limit = tokens.count - query.count
        for start in 0...limit {
            if wordStartOnly, !tokens[start].isWordStart { continue }
            var matched = true
            for offset in 0..<query.count where tokens[start + offset].char != query[offset] {
                matched = false
                break
            }
            if matched { return start }
        }
        return nil
    }

    private static func matchesWordBoundaries(_ query: [Character], in tokens: [Token]) -> Bool {
        var seen = [Bool](repeating: false, count: query.count)
        var prev = [Bool](repeating: false, count: query.count)
        for token in tokens {
            var next = [Bool](repeating: false, count: query.count)
            for j in 0..<query.count where token.char == query[j] {
                if j == 0 {
                    if token.isWordStart { next[0] = true }
                } else if prev[j - 1] || (token.isWordStart && seen[j - 1]) {
                    next[j] = true
                }
            }
            if next[query.count - 1] { return true }
            for j in 0..<query.count where next[j] { seen[j] = true }
            prev = next
        }
        return false
    }

    private static func wordBoundaryIndices(_ query: [Character], in tokens: [Token]) -> [Int]? {
        let m = query.count
        guard m > 0 else { return nil }
        var seen = [[Int]?](repeating: nil, count: m)
        var prev = [[Int]?](repeating: nil, count: m)
        for (index, token) in tokens.enumerated() {
            var next = [[Int]?](repeating: nil, count: m)
            for j in 0..<m where token.char == query[j] {
                if j == 0 {
                    if token.isWordStart { next[0] = [index] }
                } else if let prior = prev[j - 1] {
                    next[j] = prior + [index]
                } else if token.isWordStart, let prior = seen[j - 1] {
                    next[j] = prior + [index]
                }
            }
            if let complete = next[m - 1] { return complete }
            for j in 0..<m where seen[j] == nil && next[j] != nil {
                seen[j] = next[j]
            }
            prev = next
        }
        return nil
    }

    private static func subsequenceIndices(_ query: [Character], in tokens: [Token]) -> [Int]? {
        var matched: [Int] = []
        matched.reserveCapacity(query.count)
        var index = 0
        for (tokenIndex, token) in tokens.enumerated() where token.char == query[index] {
            matched.append(tokenIndex)
            index += 1
            if index == query.count { return matched }
        }
        return nil
    }

    private static func matchesSubsequence(_ query: [Character], in tokens: [Token]) -> Bool {
        subsequenceIndices(query, in: tokens) != nil
    }
}

import AppKit

struct LauncherHistory: Codable {
    private struct Pick: Codable {
        let query: String
        let path: String
    }

    private var picks: [Pick] = []

    // Only app picks are file paths, and only apps are listed by recency.
    var hasRecentApplications: Bool { picks.contains { $0.path.hasPrefix("/") } }

    mutating func record(_ app: Application, for query: String) {
        record(.application(app), for: query)
    }

    mutating func record(_ result: LauncherResult, for query: String) {
        guard let key = result.historyKey else { return }
        picks.append(Pick(query: Self.queryKey(query), path: key))
        if picks.count > 200 { picks.removeFirst(picks.count - 200) }
    }

    var recencyByPath: [String: Int] {
        var recency: [String: Int] = [:]
        for (index, pick) in picks.enumerated() { recency[pick.path] = index }
        return recency
    }

    func preferences(for query: String) -> (counts: [String: Int], preferredPath: String?) {
        guard !picks.isEmpty else { return ([:], nil) }
        let key = Self.queryKey(query)
        var counts: [String: Int] = [:]
        var lastPath: String?
        var preferredPath: String?
        for pick in picks where pick.query == key {
            counts[pick.path, default: 0] += 1
            // Only the two most recent choices for this query can override an exact match.
            preferredPath = lastPath == pick.path ? pick.path : nil
            lastPath = pick.path
        }
        return (counts, preferredPath)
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
        var matches: [(result: Self, rank: Int, picks: Int)] = []
        matches.reserveCapacity(16)

        func add(_ result: Self, rank: Int) {
            guard !preferences.counts.isEmpty, let key = result.historyKey else {
                matches.append((result, rank, 0))
                return
            }
            let effectiveRank = preferences.preferredPath == key ? -1 : rank
            matches.append((result, effectiveRank, preferences.counts[key] ?? 0))
        }

        for app in applications {
            guard app.name.utf8.count >= compiled.compactASCII.count else { continue }
            if let rank = Self.rank(indexed: app.indexedName, query: compiled) {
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
            if $0.picks != $1.picks { return $0.picks > $1.picks }
            return $0.rank < $1.rank
        }
        return matches.map(\.result)
    }

    func rank(for query: String) -> Int? {
        guard let compiled = CompiledQuery(query) else { return nil }
        if case let .systemSetting(pane) = self {
            return Self.rank(pane: IndexedPane(pane), query: compiled)
        }
        guard name.utf8.count >= compiled.compactASCII.count else { return nil }
        if case let .application(app) = self {
            return Self.rank(indexed: app.indexedName, query: compiled)
        }
        return Self.rank(indexed: IndexedText(name), query: compiled)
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
    private static let indexedPanes = SystemSettingPane.all.map(IndexedPane.init)

    private static func lowerASCII(_ byte: UInt8) -> UInt8 {
        (65...90).contains(byte) ? byte | 32 : byte
    }

    private static func isWordStart(_ bytes: [UInt8], at index: Int) -> Bool {
        guard index > 0 else { return true }
        let previous = bytes[index - 1]
        let current = bytes[index]
        switch previous {
        case 97...122: return (65...90).contains(current)
        case 65...90: return false
        case 48...57: return (97...122).contains(lowerASCII(current))
        default: return true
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

    private static func rank(pane: IndexedPane, query: CompiledQuery) -> Int? {
        if let nameRank = rank(indexed: pane.name, query: query) {
            return nameRank
        }
        var bestAliasRank: Int?
        for alias in pane.aliases {
            guard let rank = rank(indexed: alias, query: query), rank <= 2 else { continue }
            if rank == 0 { return 1 }
            bestAliasRank = 4
        }
        return bestAliasRank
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
        return nil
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
        return nil
    }

    struct Token {
        let char: Character
        let isWordStart: Bool
        let sourceIndex: Int
    }

    func matchedIndices(for query: String) -> [Int] {
        let foldedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard !foldedQuery.isEmpty else { return [] }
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
        result.reserveCapacity(text.count)
        var previous: Character?
        for (sourceIndex, character) in text.enumerated() {
            let isWordStart: Bool
            if let previous {
                let prevAlnum = previous.isLetter || previous.isNumber
                isWordStart = !prevAlnum
                    || (previous.isLowercase && character.isUppercase)
                    || (previous.isNumber && character.isLetter)
            } else {
                isWordStart = true
            }
            let folded = String(character).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            for (offset, foldedChar) in folded.enumerated() {
                result.append(Token(char: foldedChar, isWordStart: offset == 0 && isWordStart, sourceIndex: sourceIndex))
            }
            previous = character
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

final class SelectedActionBadge: NSView {
    private let label = NSTextField(labelWithString: "")
    var theme: LauncherTheme = .system { didSet { updateStyle() } }
    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue; invalidateIntrinsicContentSize(); needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 11.5, weight: .semibold)
        label.alignment = .center
        label.lineBreakMode = .byClipping
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            trailingAnchor.constraint(equalTo: label.trailingAnchor, constant: 10),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 3.5),
            bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: 3.5)
        ])
        updateStyle()
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateStyle()
    }

    private func updateStyle() {
        let palette = theme.selectedPalette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        label.textColor = isLight ? palette.accentText : palette.text
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius = rect.height / 2
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        let fill: NSColor = isLight
            ? palette.accent.withAlphaComponent(0.16)
            : NSColor.white.withAlphaComponent(DisplayOptions.increaseContrast() ? 0 : 0.11)
        let border: NSColor = isLight
            ? palette.accent.withAlphaComponent(0.36)
            : NSColor.white.withAlphaComponent(0.22)
        fill.setFill()
        path.fill()
        border.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

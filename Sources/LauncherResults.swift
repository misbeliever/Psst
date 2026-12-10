import AppKit

struct LauncherHistory: Codable {
    private struct Pick: Codable {
        let query: String
        let path: String
    }

    private var picks: [Pick] = []

    var isEmpty: Bool { picks.isEmpty }

    mutating func record(_ app: Application, for query: String) {
        picks.append(Pick(query: Self.queryKey(query), path: app.url.path))
        if picks.count > 200 { picks.removeFirst(picks.count - 200) }
    }

    var recencyByPath: [String: Int] {
        var recency: [String: Int] = [:]
        for (index, pick) in picks.enumerated() { recency[pick.path] = index }
        return recency
    }

    func counts(for query: String) -> [String: Int] {
        guard !picks.isEmpty else { return [:] }
        let key = Self.queryKey(query)
        var counts: [String: Int] = [:]
        for pick in picks where pick.query == key { counts[pick.path, default: 0] += 1 }
        return counts
    }

    private static func queryKey(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

enum LauncherResult {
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

    private var appPath: String? {
        guard case let .application(app) = self else { return nil }
        return app.url.path
    }

    static func search(_ query: String, applications: [Application], history: LauncherHistory = .init()) -> [Self] {
        if query.isEmpty {
            let recency = history.recencyByPath
            guard !recency.isEmpty else { return applications.map(Self.application) }
            return applications.sorted {
                recency[$0.url.path, default: -1] > recency[$1.url.path, default: -1]
            }.map(Self.application)
        }
        guard let compiled = CompiledQuery(query) else { return [] }
        let counts = history.counts(for: query)
        var matches: [(result: Self, rank: Int, picks: Int)] = []
        matches.reserveCapacity(16)

        for app in applications {
            if let rank = Self.rank(text: app.name, query: compiled) {
                matches.append((.application(app), rank, counts[app.url.path] ?? 0))
            }
        }
        if let rank = Self.rank(indexed: Self.settingsIndexedName, query: compiled) {
            matches.append((.settings, rank, 0))
        }
        if let rank = Self.rank(indexed: Self.clipboardIndexedName, query: compiled) {
            matches.append((.clipboardHistory, rank, 0))
        }
        for entry in Self.indexedPanes {
            if let rank = Self.rank(pane: entry, query: compiled) {
                matches.append((.systemSetting(entry.pane), rank, 0))
            }
        }

        matches.sort {
            if $0.rank == 0 || $1.rank == 0 { return $0.rank < $1.rank }
            if $0.picks != $1.picks { return $0.picks > $1.picks }
            return $0.rank < $1.rank
        }
        return matches.map(\.result)
    }

    func rank(for query: String) -> Int? {
        guard let compiled = CompiledQuery(query) else { return nil }
        if let nameRank = Self.rank(text: name, query: compiled) {
            return nameRank
        }
        guard case let .systemSetting(pane) = self else { return nil }
        var bestAliasRank: Int?
        for alias in pane.aliases {
            if let aliasRank = Self.rank(text: alias, query: compiled), aliasRank <= 2 {
                let adjusted = aliasRank == 0 ? 1 : 4
                if let current = bestAliasRank {
                    bestAliasRank = min(current, adjusted)
                } else {
                    bestAliasRank = adjusted
                }
            }
        }
        return bestAliasRank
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
                let lower = (b >= 65 && b <= 90) ? (b | 32) : b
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

    private struct IndexedText {
        let isASCII: Bool
        let lowerBytes: [UInt8]
        let wordStarts: [Bool]
        let charMask: UInt64
        let tokens: [Token]

        init(_ text: String) {
            var pureASCII = true
            for b in text.utf8 where b >= 128 { pureASCII = false; break }
            if pureASCII {
                var lower: [UInt8] = []
                var starts: [Bool] = []
                lower.reserveCapacity(text.utf8.count)
                starts.reserveCapacity(text.utf8.count)
                var mask: UInt64 = 0
                var prev: UInt8 = 0
                var hasPrev = false
                for b in text.utf8 {
                    let isStart: Bool
                    if hasPrev {
                        let prevLower = prev >= 97 && prev <= 122
                        let prevUpper = prev >= 65 && prev <= 90
                        let prevDigit = prev >= 48 && prev <= 57
                        let prevAlnum = prevLower || prevUpper || prevDigit
                        let curUpper = b >= 65 && b <= 90
                        let curLetter = curUpper || (b >= 97 && b <= 122)
                        isStart = !prevAlnum || (prevLower && curUpper) || (prevDigit && curLetter)
                    } else {
                        isStart = true
                    }
                    let lb = (b >= 65 && b <= 90) ? (b | 32) : b
                    lower.append(lb)
                    starts.append(isStart)
                    mask |= LauncherResult.asciiBit(lb)
                    prev = b
                    hasPrev = true
                }
                self.isASCII = true
                self.lowerBytes = lower
                self.wordStarts = starts
                self.charMask = mask
                self.tokens = []
            } else {
                self.isASCII = false
                self.lowerBytes = []
                self.wordStarts = []
                self.charMask = 0
                self.tokens = LauncherResult.tokens(for: text)
            }
        }
    }

    private struct IndexedPane {
        let pane: SystemSettingPane
        let name: IndexedText
        let aliases: [IndexedText]
    }

    private static let settingsIndexedName = IndexedText("Psst Settings")
    private static let clipboardIndexedName = IndexedText("Clipboard History")
    private static let indexedPanes: [IndexedPane] = SystemSettingPane.all.map { pane in
        IndexedPane(pane: pane, name: IndexedText(pane.name), aliases: pane.aliases.map(IndexedText.init))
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
            if let aliasRank = rank(indexed: alias, query: query), aliasRank <= 2 {
                let adjusted = aliasRank == 0 ? 1 : 4
                if let current = bestAliasRank {
                    bestAliasRank = min(current, adjusted)
                } else {
                    bestAliasRank = adjusted
                }
            }
        }
        return bestAliasRank
    }

    private static func rank(indexed: IndexedText, query: CompiledQuery) -> Int? {
        if query.isASCII && indexed.isASCII {
            guard (indexed.charMask & query.asciiCharMask) == query.asciiCharMask else { return nil }
            return rankASCII(lowerBytes: indexed.lowerBytes, wordStarts: indexed.wordStarts, query: query)
        }
        let tokens = indexed.isASCII ? Self.tokensFromASCII(indexed.lowerBytes, indexed.wordStarts) : indexed.tokens
        return rankUnicode(tokens: tokens, query: query)
    }

    private static func rank(text: String, query: CompiledQuery) -> Int? {
        if query.isASCII {
            // Single-pass zero-allocation ASCII check + bloom filter + byte extraction
            let utf8 = text.utf8
            let count = utf8.count
            guard count >= query.compactASCII.count else { return nil }

            var pureASCII = true
            var mask: UInt64 = 0
            for b in utf8 {
                if b >= 128 { pureASCII = false; break }
                let lb = (b >= 65 && b <= 90) ? (b | 32) : b
                mask |= asciiBit(lb)
            }
            if pureASCII {
                guard (mask & query.asciiCharMask) == query.asciiCharMask else { return nil }
                return text.utf8.withContiguousStorageIfAvailable { buf -> Int? in
                    rankASCIIBuffer(buf, query: query)
                } ?? rankASCIIFallback(text, query: query)
            }
        }
        return rankUnicode(tokens: Self.tokens(for: text), query: query)
    }

    private static func rankASCIIBuffer(_ raw: UnsafeBufferPointer<UInt8>, query: CompiledQuery) -> Int? {
        let n = raw.count
        let q = query.asciiBytes
        let qLen = q.count
        let compact = query.compactASCII
        let cLen = compact.count

        // 1. Substring check (exact / prefix / word-start / mid-substring)
        if qLen <= n {
            let limit = n - qLen
            var firstHit = -1
            var wordStartHit = false
            let q0 = q[0]
            var prev: UInt8 = 0
            for i in 0...limit {
                let b = raw[i]
                let lb = (b >= 65 && b <= 90) ? (b | 32) : b
                if lb == q0 {
                    var ok = true
                    var off = 1
                    while off < qLen {
                        let cb = raw[i + off]
                        let clb = (cb >= 65 && cb <= 90) ? (cb | 32) : cb
                        if clb != q[off] { ok = false; break }
                        off += 1
                    }
                    if ok {
                        if i == 0 { return n == qLen ? 0 : 1 }
                        if firstHit < 0 { firstHit = i }
                        let prevLower = prev >= 97 && prev <= 122
                        let prevUpper = prev >= 65 && prev <= 90
                        let prevDigit = prev >= 48 && prev <= 57
                        let prevAlnum = prevLower || prevUpper || prevDigit
                        let curUpper = b >= 65 && b <= 90
                        let curLetter = curUpper || (b >= 97 && b <= 122)
                        if !prevAlnum || (prevLower && curUpper) || (prevDigit && curLetter) {
                            wordStartHit = true
                            break
                        }
                    }
                }
                prev = b
            }
            if wordStartHit { return 2 }
            if firstHit >= 0 {
                if cLen > 0, matchesWordBoundariesRawASCII(compact, in: raw) { return 3 }
                return 4
            }
        }

        guard cLen > 0 else { return nil }
        if matchesWordBoundariesRawASCII(compact, in: raw) { return 3 }
        if cLen >= 3, matchesSubsequenceRawASCII(compact, in: raw) { return 5 }
        return nil
    }

    private static func rankASCIIFallback(_ text: String, query: CompiledQuery) -> Int? {
        let bytes = Array(text.utf8)
        return bytes.withUnsafeBufferPointer { rankASCIIBuffer($0, query: query) }
    }

    private static func rankASCII(lowerBytes: [UInt8], wordStarts: [Bool], query: CompiledQuery) -> Int? {
        let n = lowerBytes.count
        let q = query.asciiBytes
        let qLen = q.count
        let compact = query.compactASCII
        let cLen = compact.count

        if qLen <= n {
            let limit = n - qLen
            var firstHit = -1
            var wordStartHit = false
            let q0 = q[0]
            for i in 0...limit where lowerBytes[i] == q0 {
                var ok = true
                var off = 1
                while off < qLen {
                    if lowerBytes[i + off] != q[off] { ok = false; break }
                    off += 1
                }
                if ok {
                    if i == 0 { return n == qLen ? 0 : 1 }
                    if firstHit < 0 { firstHit = i }
                    if wordStarts[i] { wordStartHit = true; break }
                }
            }
            if wordStartHit { return 2 }
            if firstHit >= 0 {
                if cLen > 0, matchesWordBoundariesASCII(compact, lowerBytes: lowerBytes, wordStarts: wordStarts) { return 3 }
                return 4
            }
        }

        guard cLen > 0 else { return nil }
        if matchesWordBoundariesASCII(compact, lowerBytes: lowerBytes, wordStarts: wordStarts) { return 3 }
        if cLen >= 3, matchesSubsequenceASCII(compact, in: lowerBytes) { return 5 }
        return nil
    }

    private static func matchesWordBoundariesRawASCII(_ query: [UInt8], in raw: UnsafeBufferPointer<UInt8>) -> Bool {
        let m = query.count
        guard m > 0, m <= 64 else { return false }
        let targetBit: UInt64 = UInt64(1) << UInt64(m - 1)
        var seen: UInt64 = 0
        var prevMatch: UInt64 = 0
        var prevByte: UInt8 = 0
        for i in 0..<raw.count {
            let b = raw[i]
            let isStart: Bool
            if i == 0 {
                isStart = true
            } else {
                let prevLower = prevByte >= 97 && prevByte <= 122
                let prevUpper = prevByte >= 65 && prevByte <= 90
                let prevDigit = prevByte >= 48 && prevByte <= 57
                let prevAlnum = prevLower || prevUpper || prevDigit
                let curUpper = b >= 65 && b <= 90
                let curLetter = curUpper || (b >= 97 && b <= 122)
                isStart = !prevAlnum || (prevLower && curUpper) || (prevDigit && curLetter)
            }
            prevByte = b
            let lb = (b >= 65 && b <= 90) ? (b | 32) : b
            var next: UInt64 = 0
            if lb == query[0], isStart { next |= 1 }
            let candidates = (prevMatch << 1) | (isStart ? (seen << 1) : 0)
            if candidates != 0 {
                for j in 1..<m {
                    let bit = UInt64(1) << UInt64(j)
                    if (candidates & bit) != 0 && lb == query[j] {
                        next |= bit
                    }
                }
            }
            if (next & targetBit) != 0 { return true }
            seen |= next
            prevMatch = next
        }
        return false
    }

    private static func matchesWordBoundariesASCII(_ query: [UInt8], lowerBytes: [UInt8], wordStarts: [Bool]) -> Bool {
        let m = query.count
        guard m > 0, m <= 64 else { return false }
        let targetBit: UInt64 = UInt64(1) << UInt64(m - 1)
        var seen: UInt64 = 0
        var prevMatch: UInt64 = 0
        for i in 0..<lowerBytes.count {
            let lb = lowerBytes[i]
            let isStart = wordStarts[i]
            var next: UInt64 = 0
            if lb == query[0], isStart { next |= 1 }
            let candidates = (prevMatch << 1) | (isStart ? (seen << 1) : 0)
            if candidates != 0 {
                for j in 1..<m {
                    let bit = UInt64(1) << UInt64(j)
                    if (candidates & bit) != 0 && lb == query[j] {
                        next |= bit
                    }
                }
            }
            if (next & targetBit) != 0 { return true }
            seen |= next
            prevMatch = next
        }
        return false
    }

    private static func matchesSubsequenceRawASCII(_ query: [UInt8], in raw: UnsafeBufferPointer<UInt8>) -> Bool {
        var qi = 0
        let m = query.count
        var target = query[0]
        for i in 0..<raw.count {
            let b = raw[i]
            let lb = (b >= 65 && b <= 90) ? (b | 32) : b
            if lb == target {
                qi += 1
                if qi == m { return true }
                target = query[qi]
            }
        }
        return false
    }

    private static func matchesSubsequenceASCII(_ query: [UInt8], in lowerBytes: [UInt8]) -> Bool {
        var qi = 0
        let m = query.count
        var target = query[0]
        for lb in lowerBytes where lb == target {
            qi += 1
            if qi == m { return true }
            target = query[qi]
        }
        return false
    }

    private static func tokensFromASCII(_ lowerBytes: [UInt8], _ wordStarts: [Bool]) -> [Token] {
        var result: [Token] = []
        result.reserveCapacity(lowerBytes.count)
        for i in 0..<lowerBytes.count {
            result.append(Token(char: Character(UnicodeScalar(lowerBytes[i])), isWordStart: wordStarts[i], sourceIndex: i))
        }
        return result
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

    private struct Token {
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

    private func updateStyle() {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        label.textColor = isLight ? palette.accent : palette.text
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
            : NSColor.white.withAlphaComponent(0.11)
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

final class LauncherResultCell: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("LauncherResult")

    private let appIcon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let runningDot = RunningDotView()
    private let titleRow = NSStackView()
    private let location = NSTextField(labelWithString: "")
    private let shortcutHint = NSTextField(labelWithString: "")
    private let compactReturnHint = NSTextField(labelWithString: "↵")
    private let actionBadge = SelectedActionBadge()
    private let trailingContainer = NSView()
    private var isCompact = false
    private var isRowSelected = false
    private var currentShortcutText: String?

    private lazy var expandedConstraints = [
        titleRow.bottomAnchor.constraint(equalTo: centerYAnchor, constant: -1),
        titleRow.trailingAnchor.constraint(lessThanOrEqualTo: trailingContainer.leadingAnchor, constant: -12),
        location.topAnchor.constraint(equalTo: centerYAnchor, constant: 1),
        location.leadingAnchor.constraint(equalTo: titleRow.leadingAnchor),
        location.trailingAnchor.constraint(lessThanOrEqualTo: trailingContainer.leadingAnchor, constant: -12)
    ]
    private lazy var compactConstraints = [
        titleRow.centerYAnchor.constraint(equalTo: centerYAnchor),
        titleRow.trailingAnchor.constraint(lessThanOrEqualTo: location.leadingAnchor, constant: -10),
        location.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
        location.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -42),
        location.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.34)
    ]
    private lazy var iconWidth = appIcon.widthAnchor.constraint(equalToConstant: 30)
    private lazy var iconHeight = appIcon.heightAnchor.constraint(equalToConstant: 30)

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.reuseIdentifier
        appIcon.imageScaling = .scaleProportionallyUpOrDown
        appIcon.setAccessibilityElement(false)

        name.font = .systemFont(ofSize: 14, weight: .semibold)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        runningDot.translatesAutoresizingMaskIntoConstraints = false
        runningDot.isHidden = true

        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.spacing = 6
        titleRow.addArrangedSubview(name)
        titleRow.addArrangedSubview(runningDot)

        location.font = .systemFont(ofSize: 11.5, weight: .medium)
        location.textColor = .secondaryLabelColor
        location.lineBreakMode = .byTruncatingMiddle
        location.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        shortcutHint.font = .monospacedSystemFont(ofSize: 11.5, weight: .medium)
        shortcutHint.alignment = .right
        shortcutHint.setContentHuggingPriority(.required, for: .horizontal)
        shortcutHint.setContentCompressionResistancePriority(.required, for: .horizontal)

        compactReturnHint.font = .monospacedSystemFont(ofSize: 11.5, weight: .semibold)
        compactReturnHint.alignment = .right
        compactReturnHint.isHidden = true
        compactReturnHint.setContentHuggingPriority(.required, for: .horizontal)
        compactReturnHint.setContentCompressionResistancePriority(.required, for: .horizontal)

        actionBadge.isHidden = true
        actionBadge.setContentHuggingPriority(.required, for: .horizontal)
        actionBadge.setContentCompressionResistancePriority(.required, for: .horizontal)

        for view in [shortcutHint, compactReturnHint, actionBadge] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            trailingContainer.addSubview(view)
        }
        NSLayoutConstraint.activate([
            shortcutHint.trailingAnchor.constraint(equalTo: trailingContainer.trailingAnchor),
            shortcutHint.centerYAnchor.constraint(equalTo: trailingContainer.centerYAnchor),
            shortcutHint.leadingAnchor.constraint(greaterThanOrEqualTo: trailingContainer.leadingAnchor),
            compactReturnHint.trailingAnchor.constraint(equalTo: trailingContainer.trailingAnchor),
            compactReturnHint.centerYAnchor.constraint(equalTo: trailingContainer.centerYAnchor),
            compactReturnHint.leadingAnchor.constraint(greaterThanOrEqualTo: trailingContainer.leadingAnchor),
            actionBadge.trailingAnchor.constraint(equalTo: trailingContainer.trailingAnchor),
            actionBadge.centerYAnchor.constraint(equalTo: trailingContainer.centerYAnchor),
            actionBadge.leadingAnchor.constraint(greaterThanOrEqualTo: trailingContainer.leadingAnchor),
            trailingContainer.topAnchor.constraint(lessThanOrEqualTo: actionBadge.topAnchor),
            trailingContainer.bottomAnchor.constraint(greaterThanOrEqualTo: actionBadge.bottomAnchor)
        ])

        for view in [appIcon, titleRow, location, trailingContainer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            appIcon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            appIcon.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWidth,
            iconHeight,
            titleRow.leadingAnchor.constraint(equalTo: appIcon.trailingAnchor, constant: 12),
            trailingContainer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            trailingContainer.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        NSLayoutConstraint.activate(expandedConstraints)
    }

    required init?(coder: NSCoder) { nil }

    func display(name: String, matchedIndices: Set<Int>, location: String, icon: NSImage?, tooltip: String?,
                 isRunning: Bool, actionLabel: String, shortcutNumber: Int?,
                 isSelected: Bool, appearance: LauncherAppearance) {
        let compact = appearance.layout == .compact
        if compact != isCompact {
            NSLayoutConstraint.deactivate(isCompact ? compactConstraints : expandedConstraints)
            NSLayoutConstraint.activate(compact ? compactConstraints : expandedConstraints)
            self.location.alignment = compact ? .right : .left
            self.location.font = .systemFont(ofSize: compact ? 11 : 11.5, weight: .medium)
            isCompact = compact
        }
        let palette = appearance.theme.palette
        let nameSize: CGFloat = compact ? 13 : 14
        iconWidth.constant = appearance.layout.iconSize
        iconHeight.constant = appearance.layout.iconSize
        self.location.textColor = palette.subtext
        runningDot.color = palette.green
        runningDot.isHidden = !isRunning
        appIcon.image = icon

        if matchedIndices.isEmpty {
            self.name.font = .systemFont(ofSize: nameSize, weight: .semibold)
            self.name.textColor = palette.text
            self.name.stringValue = name
        } else {
            let baseFont = NSFont.systemFont(ofSize: nameSize, weight: .semibold)
            let matchFont = NSFont.systemFont(ofSize: nameSize, weight: .bold)
            let attributed = NSMutableAttributedString(
                string: name,
                attributes: [.font: baseFont, .foregroundColor: palette.text]
            )
            var utf16Offset = 0
            for (index, character) in name.enumerated() {
                let utf16Length = character.utf16.count
                if matchedIndices.contains(index) {
                    attributed.addAttributes(
                        [.foregroundColor: palette.accent, .font: matchFont],
                        range: NSRange(location: utf16Offset, length: utf16Length)
                    )
                }
                utf16Offset += utf16Length
            }
            self.name.attributedStringValue = attributed
        }

        self.location.stringValue = location
        toolTip = tooltip

        actionBadge.theme = appearance.theme
        actionBadge.text = "\(actionLabel) ↵"
        compactReturnHint.textColor = palette.accent
        shortcutHint.textColor = palette.muted.withAlphaComponent(0.82)
        currentShortcutText = shortcutNumber.map { "⌘\($0)" }
        shortcutHint.stringValue = currentShortcutText ?? ""
        setSelectedState(isSelected)
    }

    func setSelectedState(_ selected: Bool) {
        isRowSelected = selected
        actionBadge.isHidden = !selected || isCompact
        compactReturnHint.isHidden = !selected || !isCompact
        shortcutHint.isHidden = selected || currentShortcutText == nil
    }
}

final class LauncherResultRow: NSTableRowView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var usesFloatingSelection = true { didSet { if oldValue != usesFloatingSelection { needsDisplay = true } } }
    private var isHovered = false { didSet { if oldValue != isHovered { needsDisplay = true } } }
    private var isPressed = false { didSet { if oldValue != isPressed { needsDisplay = true } } }

    override var isSelected: Bool {
        didSet {
            guard numberOfColumns > 0, let cell = view(atColumn: 0) as? LauncherResultCell else { return }
            cell.setSelectedState(isSelected)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited],
            owner: self, userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        super.mouseDown(with: event)
        isPressed = false
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard (isHovered || isPressed), !isSelected else { return }
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let rect = bounds.insetBy(dx: 0.5, dy: 2)
        let radius: CGFloat = bounds.height < 40 ? 9 : 12
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        let fill: NSColor = isLight
            ? theme.palette.surface0.withAlphaComponent(isPressed ? 0.68 : 0.45)
            : NSColor.white.withAlphaComponent(isPressed ? 0.11 : 0.055)
        fill.setFill()
        path.fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        if usesFloatingSelection {
            guard isPressed else { return }
            let selection = bounds.insetBy(dx: 0.5, dy: 2)
            let radius: CGFloat = bounds.height < 40 ? 9 : 12
            theme.palette.accent.withAlphaComponent(0.08).setFill()
            NSBezierPath(roundedRect: selection, xRadius: radius, yRadius: radius).fill()
            return
        }
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let selection = bounds.insetBy(dx: 0.5, dy: 2)
        let radius: CGFloat = bounds.height < 40 ? 9 : 12
        let path = NSBezierPath(roundedRect: selection, xRadius: radius, yRadius: radius)

        let baseAlpha: CGFloat
        if contrast {
            baseAlpha = isLight ? 0.30 : 0.36
        } else {
            baseAlpha = isLight ? 0.14 : 0.20
        }
        let fillAlpha = isPressed ? min(0.45, baseAlpha + 0.08) : baseAlpha
        palette.accent.withAlphaComponent(fillAlpha).setFill()
        path.fill()

        if !isLight {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            let sheen = NSGradient(starting: NSColor.white.withAlphaComponent(0.08),
                                   ending: NSColor.white.withAlphaComponent(0.0))
            sheen?.draw(in: NSRect(x: selection.minX, y: selection.midY,
                                   width: selection.width, height: selection.height / 2), angle: -90)
            NSGraphicsContext.restoreGraphicsState()
        }

        let borderAlpha: CGFloat = contrast ? 0.65 : (isLight ? 0.36 : 0.42)
        palette.accent.withAlphaComponent(borderAlpha).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

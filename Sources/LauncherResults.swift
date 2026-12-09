import AppKit

struct LauncherHistory: Codable {
    private struct Pick: Codable {
        let query: String
        let path: String
    }

    private var picks: [Pick] = []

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
    case settings
    case clipboardHistory
    case clipboardEntry(String)

    var name: String {
        switch self {
        case let .application(app): app.name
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
        let apps = applications.map(Self.application)
        if query.isEmpty {
            let recency = history.recencyByPath
            guard !recency.isEmpty else { return apps }
            return applications.sorted {
                recency[$0.url.path, default: -1] > recency[$1.url.path, default: -1]
            }.map(Self.application)
        }
        let counts = history.counts(for: query)
        return (apps + [.settings, .clipboardHistory])
            .compactMap { result -> (result: Self, rank: Int, picks: Int)? in
                guard let rank = result.rank(for: query) else { return nil }
                let picks = result.appPath.flatMap { counts[$0] } ?? 0
                return (result: result, rank: rank, picks: picks)
            }
            .sorted {
                if $0.rank == 0 || $1.rank == 0 { return $0.rank < $1.rank }
                if $0.picks != $1.picks { return $0.picks > $1.picks }
                return $0.rank < $1.rank
            }
            .map(\.result)
    }

    func rank(for query: String) -> Int? {
        let foldedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard !foldedQuery.isEmpty else { return nil }
        let queryChars = Array(foldedQuery)
        let tokens = Self.tokens(for: name)
        let compactQuery = queryChars.filter { !$0.isWhitespace }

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
    }

    private static func tokens(for text: String) -> [Token] {
        var result: [Token] = []
        result.reserveCapacity(text.count)
        var previous: Character?
        for character in text {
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
                result.append(Token(char: foldedChar, isWordStart: offset == 0 && isWordStart))
            }
            previous = character
        }
        return result
    }

    private static func substringIndex(of query: [Character], in tokens: [Token],
                                       wordStartOnly: Bool = false) -> Int? {
        guard !query.isEmpty, query.count <= tokens.count else { return nil }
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
        var prev = Array(repeating: false, count: query.count)
        var seen = Array(repeating: false, count: query.count)
        for token in tokens {
            var next = Array(repeating: false, count: query.count)
            for j in 0..<query.count where token.char == query[j] {
                if j == 0 {
                    next[0] = token.isWordStart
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

    private static func matchesSubsequence(_ query: [Character], in tokens: [Token]) -> Bool {
        var index = 0
        for token in tokens where token.char == query[index] {
            index += 1
            if index == query.count { return true }
        }
        return false
    }
}

final class LauncherSurface: NSView {
    var color = NSColor.windowBackgroundColor {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        color.withAlphaComponent(reduceTransparency ? 1 : 0.78).setFill()
        dirtyRect.fill()
    }
}

final class LauncherResultCell: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("LauncherResult")

    private let appIcon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let location = NSTextField(labelWithString: "")
    private var isCompact = false
    private lazy var expandedConstraints = [
        name.bottomAnchor.constraint(equalTo: centerYAnchor, constant: -1),
        name.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
        location.topAnchor.constraint(equalTo: centerYAnchor, constant: 1),
        location.leadingAnchor.constraint(equalTo: name.leadingAnchor),
        location.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12)
    ]
    private lazy var compactConstraints = [
        name.centerYAnchor.constraint(equalTo: centerYAnchor),
        name.trailingAnchor.constraint(lessThanOrEqualTo: location.leadingAnchor, constant: -9),
        location.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
        location.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        location.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.45)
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
        location.font = .systemFont(ofSize: 11, weight: .medium)
        location.textColor = .secondaryLabelColor
        location.lineBreakMode = .byTruncatingMiddle

        location.setContentCompressionResistancePriority(.defaultHigh + 1, for: .horizontal)
        for view in [appIcon, name, location] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            appIcon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            appIcon.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconWidth,
            iconHeight,
            name.leadingAnchor.constraint(equalTo: appIcon.trailingAnchor, constant: 12)
        ])
        NSLayoutConstraint.activate(expandedConstraints)
    }

    required init?(coder: NSCoder) { nil }

    func display(name: String, location: String, icon: NSImage?, tooltip: String?,
                 appearance: LauncherAppearance) {
        let compact = appearance.layout == .compact
        if compact != isCompact {
            NSLayoutConstraint.deactivate(isCompact ? compactConstraints : expandedConstraints)
            NSLayoutConstraint.activate(compact ? compactConstraints : expandedConstraints)
            self.location.alignment = compact ? .right : .left
            isCompact = compact
        }
        iconWidth.constant = appearance.layout.iconSize
        iconHeight.constant = appearance.layout.iconSize
        self.name.textColor = appearance.theme.colors.text
        self.location.textColor = appearance.theme.colors.secondary
        appIcon.image = icon
        self.name.stringValue = name
        self.location.stringValue = location
        toolTip = tooltip
    }
}

final class LauncherResultRow: NSTableRowView {
    var accent = NSColor.controlAccentColor

    override func drawSelection(in dirtyRect: NSRect) {
        let selection = bounds.insetBy(dx: 2, dy: 2)
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        accent.withAlphaComponent(contrast ? 0.42 : 0.22).setFill()
        let radius: CGFloat = bounds.height < 40 ? 9 : 12
        NSBezierPath(roundedRect: selection, xRadius: radius, yRadius: radius).fill()
    }
}

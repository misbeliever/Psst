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
        let apps = applications.map(Self.application)
        if query.isEmpty {
            let recency = history.recencyByPath
            guard !recency.isEmpty else { return apps }
            return applications.sorted {
                recency[$0.url.path, default: -1] > recency[$1.url.path, default: -1]
            }.map(Self.application)
        }
        let counts = history.counts(for: query)
        let panes = SystemSettingPane.all.map(Self.systemSetting)
        return (apps + [.settings, .clipboardHistory] + panes)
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
        if let nameRank = Self.rank(text: name, for: query) {
            return nameRank
        }
        guard case let .systemSetting(pane) = self else { return nil }
        var bestAliasRank: Int?
        for alias in pane.aliases {
            if let aliasRank = Self.rank(text: alias, for: query), aliasRank <= 2 {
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

    private static func rank(text: String, for query: String) -> Int? {
        let foldedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard !foldedQuery.isEmpty else { return nil }
        let queryChars = Array(foldedQuery)
        let tokens = Self.tokens(for: text)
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

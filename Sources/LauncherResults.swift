import AppKit

enum LauncherResult {
    case application(Application)
    case settings

    var name: String {
        switch self {
        case let .application(app): app.name
        case .settings: "Psst Settings"
        }
    }

    static func search(_ query: String, applications: [Application]) -> [Self] {
        let apps = applications.map(Self.application)
        guard !query.isEmpty else { return apps }
        return (apps + [.settings])
            .map { ($0, $0.rank(for: query)) }
            .filter { $0.1 < 3 }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    func rank(for query: String) -> Int {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        guard let range = name.range(of: query, options: options) else { return 3 }
        if range == name.startIndex..<name.endIndex { return 0 }
        return range.lowerBound == name.startIndex ? 1 : 2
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
            appIcon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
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
        accent.setFill()
        let marker = NSRect(x: selection.minX + 5, y: selection.midY - 9, width: 3, height: 18)
        NSBezierPath(roundedRect: marker, xRadius: 1.5, yRadius: 1.5).fill()
    }
}

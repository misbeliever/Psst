import AppKit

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

import AppKit

final class LauncherSurface: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true; updateRimLayer() } }
    var opacity: Double = LauncherAppearance.defaultOpacity { didSet { needsDisplay = true; updateRimLayer() } }
    var cornerRadius: CGFloat = 20 { didSet { needsDisplay = true; updateRimLayer() } }
    var drawRim = true { didSet { updateRimLayer() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        updateRimLayer()
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateRimLayer()
    }

    private func updateRimLayer() {
        guard let layer else { return }
        layer.cornerCurve = .continuous
        layer.cornerRadius = cornerRadius
        layer.masksToBounds = cornerRadius > 0
        guard drawRim else {
            layer.borderWidth = 0
            layer.borderColor = nil
            return
        }
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let solid = DisplayOptions.reduceTransparency() || contrast
        let alpha = CGFloat(solid ? 1.0 : opacity)
        let rimColor: NSColor
        if isLight {
            rimColor = palette.border.withAlphaComponent(contrast ? 0.65 : 0.34)
        } else {
            let boost: CGFloat = max(0.11, (1.0 - alpha) * 0.26)
            rimColor = NSColor.white.withAlphaComponent(contrast ? 0.34 : boost)
        }
        layer.borderWidth = contrast ? 1.5 : 1.0
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.borderColor = rimColor.cgColor
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let solid = DisplayOptions.reduceTransparency() || contrast
        let alpha = CGFloat(solid ? 1.0 : opacity)

        palette.base.withAlphaComponent(alpha).setFill()
        bounds.fill()

        // Delicate top-down Liquid Glass sheen — subtly tinted with the theme accent on Catppuccin themes.
        if !solid {
            let sheenAlpha: CGFloat = isLight
                ? max(0.08, (1.0 - alpha) * 0.28)
                : max(0.05, (1.0 - alpha) * 0.16)
            let sheenBase: NSColor = if theme == .system || isLight {
                .white
            } else {
                NSColor.white.blended(withFraction: 0.35, of: palette.accent) ?? .white
            }
            let sheen = NSGradient(starting: sheenBase.withAlphaComponent(sheenAlpha),
                                   ending: sheenBase.withAlphaComponent(0))
            let topBand = NSRect(x: 0, y: bounds.height * 0.56, width: bounds.width, height: bounds.height * 0.44)
            sheen?.draw(in: topBand, angle: -90)
        }
    }
}

final class HairlineView: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

    override func draw(_ dirtyRect: NSRect) {
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let color = isLight
            ? theme.palette.border.withAlphaComponent(contrast ? 0.65 : 0.32)
            : NSColor.white.withAlphaComponent(contrast ? 0.28 : 0.09)
        color.setFill()
        bounds.fill()
    }
}

final class FooterWashView: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var opacity: Double = LauncherAppearance.defaultOpacity { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let solid = DisplayOptions.reduceTransparency() || DisplayOptions.increaseContrast()
        let alpha: CGFloat
        if solid {
            alpha = 1.0
        } else if isLight {
            alpha = max(0.14, CGFloat(opacity) * 0.42)
        } else {
            alpha = max(0.10, CGFloat(opacity) * 0.30)
        }
        theme.palette.mantle.withAlphaComponent(alpha).setFill()
        bounds.fill()
    }
}

final class KeycapView: NSView {
    private let label = NSTextField(labelWithString: "")
    var theme: LauncherTheme = .system { didSet { updateStyle() } }
    var isAccent = false { didSet { updateStyle() } }
    var text: String {
        get { label.stringValue }
        set { label.stringValue = newValue; invalidateIntrinsicContentSize(); needsDisplay = true }
    }
    var fontSize: CGFloat = 11 {
        didSet { label.font = .monospacedSystemFont(ofSize: fontSize, weight: .medium); invalidateIntrinsicContentSize() }
    }
    var horizontalPadding: CGFloat = 6 { didSet { updateInsets() } }
    var verticalPadding: CGFloat = 2.5 { didSet { updateInsets() } }

    private var leadingConstraint: NSLayoutConstraint!
    private var trailingConstraint: NSLayoutConstraint!
    private var topConstraint: NSLayoutConstraint!
    private var bottomConstraint: NSLayoutConstraint!

    init(_ text: String, fontSize: CGFloat = 11) {
        self.fontSize = fontSize
        super.init(frame: .zero)
        label.stringValue = text
        label.font = .monospacedSystemFont(ofSize: fontSize, weight: .medium)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        leadingConstraint = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding)
        trailingConstraint = trailingAnchor.constraint(equalTo: label.trailingAnchor, constant: horizontalPadding)
        topConstraint = label.topAnchor.constraint(equalTo: topAnchor, constant: verticalPadding)
        bottomConstraint = bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: verticalPadding)
        NSLayoutConstraint.activate([leadingConstraint, trailingConstraint, topConstraint, bottomConstraint])
        updateStyle()
    }

    required init?(coder: NSCoder) { nil }

    private func updateInsets() {
        leadingConstraint.constant = horizontalPadding
        trailingConstraint.constant = horizontalPadding
        topConstraint.constant = verticalPadding
        bottomConstraint.constant = verticalPadding
        invalidateIntrinsicContentSize()
    }

    private func updateStyle() {
        let palette = theme.palette
        label.textColor = isAccent ? palette.accentText : palette.subtext
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)

        let contrast = DisplayOptions.increaseContrast()
        let fill: NSColor
        let border: NSColor
        if isAccent {
            fill = palette.accent.withAlphaComponent(isLight ? 0.14 : 0.18)
            border = contrast ? palette.accentText : palette.accent.withAlphaComponent(isLight ? 0.38 : 0.42)
        } else if isLight {
            fill = palette.surface0.withAlphaComponent(0.55)
            border = palette.border.withAlphaComponent(contrast ? 0.78 : 0.45)
        } else {
            fill = NSColor.white.withAlphaComponent(0.07)
            border = NSColor.white.withAlphaComponent(contrast ? 0.38 : 0.14)
        }
        fill.setFill()
        path.fill()
        border.setStroke()
        path.lineWidth = contrast ? 1.25 : 1
        path.stroke()
    }
}

/// A custom-drawn button. A plain NSControl is invisible to VoiceOver.
class LauncherButton: NSControl {
    override var acceptsFirstResponder: Bool { isEnabled && NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }

    override init(frame: NSRect) {
        super.init(frame: frame)
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { nil }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }

    override func keyDown(with event: NSEvent) {
        guard event.characters == " ",
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        if !event.isARepeat, isEnabled, let action {
            sendAction(action, to: target)
        }
    }

    override func isAccessibilityEnabled() -> Bool { isEnabled }
    // The button speaks for the labels and keycaps inside it.
    override func accessibilityChildren() -> [Any]? { [] }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, let action else { return false }
        return sendAction(action, to: target)
    }
}

final class ActionPillButton: LauncherButton {
    private let stack = NSStackView()
    private let iconView = NSImageView()
    private let textLabel = NSTextField(labelWithString: "")
    private var hovered = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    var theme: LauncherTheme = .system { didSet { updateStyle() } }
    var isActive = false { didSet { updateStyle() } }
    var isCompact = false { didSet { updateMetrics() } }
    override func accessibilityValue() -> Any? { isActive ? 1 : 0 }
    var cornerRadius: CGFloat = 11 { didSet { needsDisplay = true } }
    private let baseFontSize: CGFloat
    private var leadingConstraint: NSLayoutConstraint!
    private var trailingConstraint: NSLayoutConstraint!
    private var topConstraint: NSLayoutConstraint!
    private var bottomConstraint: NSLayoutConstraint!

    init(title: String, symbolName: String? = nil, fontSize: CGFloat = 11.5) {
        self.baseFontSize = fontSize
        super.init(frame: .zero)
        textLabel.stringValue = title
        textLabel.font = .systemFont(ofSize: fontSize, weight: .medium)
        textLabel.lineBreakMode = .byClipping

        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false

        if let symbolName {
            iconView.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            iconView.symbolConfiguration = .init(pointSize: fontSize - 0.5, weight: .medium)
            stack.addArrangedSubview(iconView)
        }
        stack.addArrangedSubview(textLabel)
        addSubview(stack)
        leadingConstraint = stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9)
        trailingConstraint = trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: 9)
        topConstraint = stack.topAnchor.constraint(equalTo: topAnchor, constant: 4)
        bottomConstraint = bottomAnchor.constraint(equalTo: stack.bottomAnchor, constant: 4)
        NSLayoutConstraint.activate([leadingConstraint, trailingConstraint, topConstraint, bottomConstraint])
        setAccessibilityRole(.checkBox)
        updateStyle()
    }

    required init?(coder: NSCoder) { nil }

    private func updateMetrics() {
        let size = isCompact ? max(10.5, baseFontSize - 1) : baseFontSize
        textLabel.font = .systemFont(ofSize: size, weight: .medium)
        iconView.symbolConfiguration = .init(pointSize: size - 0.5, weight: .medium)
        cornerRadius = isCompact ? 9 : 11
        leadingConstraint.constant = isCompact ? 7 : 9
        trailingConstraint.constant = isCompact ? 7 : 9
        topConstraint.constant = isCompact ? 3 : 4
        bottomConstraint.constant = isCompact ? 3 : 4
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    var labelText: String {
        get { textLabel.stringValue }
        set { textLabel.stringValue = newValue; invalidateIntrinsicContentSize(); needsDisplay = true }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false; pressed = false }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
        var inside = true
        if let window {
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                inside = bounds.contains(convert(next.locationInWindow, from: nil))
                pressed = inside
                if next.type == .leftMouseUp { break }
            }
        }
        pressed = false
        if !inside { hovered = false }
        if inside, let action { sendAction(action, to: target) }
    }

    private func updateStyle() {
        let palette = theme.palette
        let fg = isActive ? palette.accentText : palette.subtext
        textLabel.textColor = fg
        iconView.contentTintColor = fg
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

        let fill: NSColor
        let border: NSColor
        if isActive {
            fill = palette.accent.withAlphaComponent(isLight ? 0.16 : 0.22)
            border = contrast ? palette.accentText : palette.accent.withAlphaComponent(0.45)
        } else if isLight {
            let alpha: CGFloat = pressed ? 0.72 : (hovered ? 0.62 : 0.45)
            fill = palette.surface0.withAlphaComponent(alpha)
            border = palette.border.withAlphaComponent(contrast ? 0.75 : (hovered ? 0.55 : 0.38))
        } else {
            let alpha: CGFloat = pressed ? 0.16 : (hovered ? 0.12 : 0.07)
            fill = NSColor.white.withAlphaComponent(alpha)
            border = NSColor.white.withAlphaComponent(contrast ? 0.38 : (hovered ? 0.24 : 0.15))
        }
        fill.setFill()
        path.fill()
        border.setStroke()
        path.lineWidth = contrast ? 1.25 : 1
        path.stroke()
    }
}

final class RunningDotView: NSView {
    var color: NSColor = .systemGreen { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: 7, height: 7) }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}

final class FooterActionButton: LauncherButton {
    private let actionLabel = NSTextField(labelWithString: "Open")
    private let returnKey = KeycapView("↵")
    private var hovered = false { didSet { updateAlpha() } }
    private var pressed = false { didSet { updateAlpha() } }

    var theme: LauncherTheme = .system { didSet { updateStyle() } }
    var titleText: String {
        get { actionLabel.stringValue }
        set { actionLabel.stringValue = newValue; setAccessibilityLabel(newValue) }
    }
    var keyText: String {
        get { returnKey.text }
        set { returnKey.text = newValue }
    }
    var isCompact = false { didSet { updateStyle() } }

    override var isEnabled: Bool {
        didSet { updateAlpha() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        returnKey.isAccent = true
        let stack = NSStackView(views: [actionLabel, returnKey])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setAccessibilityLabel(actionLabel.stringValue)
        updateStyle()
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false; pressed = false }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
        let inside = trackPressUntilMouseUp()
        pressed = false
        if !inside { hovered = false }
        if inside, let action { sendAction(action, to: target) }
    }

    private func trackPressUntilMouseUp() -> Bool {
        guard let window else { return true }
        var inside = true
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let point = convert(next.locationInWindow, from: nil)
            inside = bounds.contains(point)
            pressed = inside
            if next.type == .leftMouseUp { break }
        }
        return inside
    }

    private func updateAlpha() {
        alphaValue = isEnabled ? (pressed ? 0.65 : (hovered ? 0.84 : 1.0)) : 0.42
    }

    private func updateStyle() {
        actionLabel.font = .systemFont(ofSize: isCompact ? 11.5 : 12, weight: .semibold)
        actionLabel.textColor = theme.palette.accentText
        returnKey.theme = theme
        updateAlpha()
    }
}

final class SelectionPillView: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func move(to targetFrame: NSRect, animated: Bool) {
        guard let layer else {
            frame = targetFrame
            isHidden = false
            return
        }
        let shouldAnimate = animated && !isHidden && frame.size == targetFrame.size
        let currentPos = layer.presentation()?.position ?? layer.position

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = false
        frame = targetFrame
        let targetPos = layer.position
        CATransaction.commit()

        if shouldAnimate, hypot(targetPos.x - currentPos.x, targetPos.y - currentPos.y) > 0.5 {
            let spring = CASpringAnimation(keyPath: "position")
            spring.mass = 1.0
            spring.stiffness = 620
            spring.damping = 49.8 // Critically damped (2 * sqrt(620)) — crisp slide, zero overshoot
            spring.fromValue = NSValue(point: currentPos)
            spring.toValue = NSValue(point: targetPos)
            spring.duration = spring.settlingDuration
            layer.add(spring, forKey: "selectionSlide")
        } else {
            layer.removeAnimation(forKey: "selectionSlide")
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let layout: LauncherLayout = bounds.height < 36 ? .compact : .expanded
        theme.drawSelection(in: bounds.insetBy(dx: 0.5, dy: 0.5), radius: layout.selectionRadius,
                            appearance: effectiveAppearance)
    }
}

final class ClipboardPreviewView: NSView {
    private let headerLabel = NSTextField(labelWithString: "")
    private let summaryLabel = NSTextField(labelWithString: "")
    private let divider = HairlineView()
    private let scrollView = NSScrollView()
    let textView = NSTextView()
    private var theme: LauncherTheme = .system
    private var cornerRadius: CGFloat = LauncherLayout.expanded.selectionRadius

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        setAccessibilityElement(false)

        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        summaryLabel.font = .systemFont(ofSize: 11, weight: .medium)
        summaryLabel.alignment = .right
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        divider.translatesAutoresizingMaskIntoConstraints = false

        let headerBar = NSView()
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerLabel)
        headerBar.addSubview(summaryLabel)

        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 12, height: 10)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.setAccessibilityLabel("Clipboard entry preview")

        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        addSubview(headerBar)
        addSubview(divider)
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            headerBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerBar.topAnchor.constraint(equalTo: topAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 30),

            headerLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 12),
            headerLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            summaryLabel.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -12),
            summaryLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            summaryLabel.leadingAnchor.constraint(greaterThanOrEqualTo: headerLabel.trailingAnchor, constant: 12),

            divider.leadingAnchor.constraint(equalTo: leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.topAnchor.constraint(equalTo: headerBar.bottomAnchor),

            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: divider.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        isHidden = true
        applySurfaceStyle()
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applySurfaceStyle()
    }

    func display(text: String, summary: String, theme: LauncherTheme, layout: LauncherLayout) {
        self.theme = theme
        cornerRadius = layout.selectionRadius
        let palette = theme.palette

        headerLabel.attributedStringValue = NSAttributedString(
            string: "CLIPBOARD PREVIEW",
            attributes: [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: palette.muted,
                .kern: 0.8
            ]
        )
        summaryLabel.stringValue = summary
        summaryLabel.textColor = palette.subtext
        divider.theme = theme

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        let font = NSFont.systemFont(ofSize: layout == .compact ? 12 : 12.5, weight: .regular)
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: palette.text,
                .paragraphStyle: paragraph
            ]
        )
        textView.textStorage?.setAttributedString(attributed)
        textView.scroll(.zero)
        applySurfaceStyle()
    }

    /// Moves almost one screenful, so a line or two stays in view.
    func scrollPage(down: Bool) {
        if let layout = textView.textLayoutManager { layout.ensureLayout(for: layout.documentRange) }
        textView.sizeToFit()
        let clip = scrollView.contentView
        let page = max(20, clip.bounds.height - 36), end = max(0, textView.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: min(end, max(0, clip.bounds.minY + (down ? page : -page)))))
        scrollView.reflectScrolledClipView(clip)
    }

    private func applySurfaceStyle() {
        guard let layer else { return }
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let solid = DisplayOptions.reduceTransparency() || contrast

        layer.cornerCurve = .continuous
        layer.cornerRadius = cornerRadius
        layer.borderWidth = contrast ? 1.25 : 1.0
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let fill = isLight
                ? palette.surface0.withAlphaComponent(solid ? 0.92 : 0.45)
                : NSColor.white.withAlphaComponent(solid ? 0.09 : 0.055)
            let border = isLight
                ? palette.border.withAlphaComponent(contrast ? 0.72 : 0.36)
                : NSColor.white.withAlphaComponent(contrast ? 0.36 : 0.13)
            layer.backgroundColor = fill.cgColor
            layer.borderColor = border.cgColor
        }
    }
}

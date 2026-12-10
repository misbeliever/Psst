import AppKit

final class LauncherSurface: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var opacity: Double = LauncherAppearance.defaultOpacity { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 20 { didSet { needsDisplay = true } }
    var drawRim = true { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let alpha = CGFloat(reduceTransparency ? 1.0 : opacity)
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast

        let shape = NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()

        palette.base.withAlphaComponent(alpha).setFill()
        bounds.fill()

        // Delicate top-down Liquid Glass sheen — subtly tinted with the theme accent on Catppuccin themes.
        if !reduceTransparency {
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

        NSGraphicsContext.restoreGraphicsState()

        guard drawRim else { return }
        let rimRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let rim = NSBezierPath(roundedRect: rimRect, xRadius: max(0, cornerRadius - 0.5),
                               yRadius: max(0, cornerRadius - 0.5))
        rim.lineWidth = contrast ? 1.5 : 1.0
        let rimColor: NSColor
        if isLight {
            rimColor = palette.border.withAlphaComponent(contrast ? 0.65 : 0.34)
        } else {
            let boost: CGFloat = max(0.11, (1.0 - alpha) * 0.26)
            rimColor = NSColor.white.withAlphaComponent(contrast ? 0.34 : boost)
        }
        rimColor.setStroke()
        rim.stroke()
    }
}

final class HairlineView: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }

    override func draw(_ dirtyRect: NSRect) {
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let color = isLight
            ? theme.palette.border.withAlphaComponent(0.32)
            : NSColor.white.withAlphaComponent(0.09)
        color.setFill()
        bounds.fill()
    }
}

final class FooterWashView: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var opacity: Double = LauncherAppearance.defaultOpacity { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let alpha: CGFloat = isLight
            ? max(0.14, CGFloat(opacity) * 0.42)
            : max(0.10, CGFloat(opacity) * 0.30)
        theme.palette.mantle.withAlphaComponent(alpha).setFill()
        bounds.fill()
    }
}

final class GlassCardView: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 12 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

        let fill: NSColor = if theme == .system {
            (isLight ? NSColor.white : NSColor.white).withAlphaComponent(isLight ? 0.52 : 0.06)
        } else if isLight {
            palette.mantle.withAlphaComponent(0.74)
        } else {
            palette.surface0.withAlphaComponent(0.50)
        }
        fill.setFill()
        path.fill()

        let stroke: NSColor = isLight
            ? palette.border.withAlphaComponent(0.36)
            : NSColor.white.withAlphaComponent(0.10)
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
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
        label.textColor = isAccent ? palette.accent : palette.subtext
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)

        let fill: NSColor
        let border: NSColor
        if isAccent {
            fill = palette.accent.withAlphaComponent(isLight ? 0.14 : 0.18)
            border = palette.accent.withAlphaComponent(isLight ? 0.38 : 0.42)
        } else if isLight {
            fill = palette.surface0.withAlphaComponent(0.55)
            border = palette.border.withAlphaComponent(0.45)
        } else {
            fill = NSColor.white.withAlphaComponent(0.07)
            border = NSColor.white.withAlphaComponent(0.14)
        }
        fill.setFill()
        path.fill()
        border.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

final class ActionPillButton: NSControl {
    private let stack = NSStackView()
    private let iconView = NSImageView()
    private let textLabel = NSTextField(labelWithString: "")
    private var hovered = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }

    var theme: LauncherTheme = .system { didSet { updateStyle() } }
    var isActive = false { didSet { updateStyle() } }
    var cornerRadius: CGFloat = 11 { didSet { needsDisplay = true } }

    init(title: String, symbolName: String? = nil, fontSize: CGFloat = 11.5) {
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
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: 9),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            bottomAnchor.constraint(equalTo: stack.bottomAnchor, constant: 4)
        ])
        updateStyle()
    }

    required init?(coder: NSCoder) { nil }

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
        if let action { sendAction(action, to: target) }
        pressed = false
    }

    private func updateStyle() {
        let palette = theme.palette
        let fg = isActive ? palette.accent : palette.subtext
        textLabel.textColor = fg
        iconView.contentTintColor = fg
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

        let fill: NSColor
        let border: NSColor
        if isActive {
            fill = palette.accent.withAlphaComponent(isLight ? 0.16 : 0.22)
            border = palette.accent.withAlphaComponent(0.45)
        } else if isLight {
            let alpha: CGFloat = pressed ? 0.72 : (hovered ? 0.62 : 0.45)
            fill = palette.surface0.withAlphaComponent(alpha)
            border = palette.border.withAlphaComponent(hovered ? 0.55 : 0.38)
        } else {
            let alpha: CGFloat = pressed ? 0.16 : (hovered ? 0.12 : 0.07)
            fill = NSColor.white.withAlphaComponent(alpha)
            border = NSColor.white.withAlphaComponent(hovered ? 0.24 : 0.15)
        }
        fill.setFill()
        path.fill()
        border.setStroke()
        path.lineWidth = 1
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

final class FooterActionButton: NSControl {
    private let actionLabel = NSTextField(labelWithString: "Open")
    private let returnKey = KeycapView("↵")
    private var hovered = false { didSet { updateAlpha() } }
    private var pressed = false { didSet { updateAlpha() } }

    var theme: LauncherTheme = .system { didSet { updateStyle() } }
    var titleText: String {
        get { actionLabel.stringValue }
        set { actionLabel.stringValue = newValue; setAccessibilityLabel(newValue) }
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
        setAccessibilityRole(.button)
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
        actionLabel.textColor = theme.palette.accent
        returnKey.theme = theme
        returnKey.fontSize = isCompact ? 10 : 10.5
        updateAlpha()
    }
}

class SettingsButton: NSButton {
    override var acceptsFirstResponder: Bool { isEnabled }
    override var mouseDownCanMoveWindow: Bool { false }
    override var focusRingMaskBounds: NSRect { bounds }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }

    override func keyDown(with event: NSEvent) {
        guard event.characters == " ", event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        if !event.isARepeat { performClick(nil) }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        performClick(nil)
        return true
    }

    override func accessibilityValue() -> Any? { state.rawValue }
}

final class ThemeSwitch: SettingsButton {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var isWindowActive = true { didSet { if oldValue != isWindowActive { needsDisplay = true } } }
    var isOn: Bool {
        get { state == .on }
        set { state = newValue ? .on : .off }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: 38, height: 22) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setButtonType(.switch)
        title = ""
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        focusRingType = .exterior
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let trackRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius = trackRect.height / 2
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: radius, yRadius: radius)

        if isOn {
            let activeFill = theme.accentColor(windowActive: isWindowActive, appearance: effectiveAppearance)
            activeFill.setFill()
            trackPath.fill()
        } else {
            let offFill: NSColor = isLight
                ? palette.surface1.withAlphaComponent(isWindowActive ? 0.78 : 0.55)
                : NSColor.white.withAlphaComponent(isWindowActive ? 0.16 : 0.10)
            offFill.setFill()
            trackPath.fill()
            let stroke: NSColor = isLight
                ? palette.border.withAlphaComponent(0.35)
                : NSColor.white.withAlphaComponent(0.10)
            stroke.setStroke()
            trackPath.lineWidth = 1
            trackPath.stroke()
        }

        let inset: CGFloat = 2.5
        let knobHeight = bounds.height - inset * 2
        let knobWidth = isHighlighted ? knobHeight + 3 : knobHeight
        let knobX = isOn ? (bounds.width - inset - knobWidth) : inset
        let knobRect = NSRect(x: knobX, y: inset, width: knobWidth, height: knobHeight)
        let knobPath = NSBezierPath(roundedRect: knobRect, xRadius: knobHeight / 2, yRadius: knobHeight / 2)

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
        shadow.shadowBlurRadius = 2.5
        shadow.shadowOffset = NSSize(width: 0, height: -0.8)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.white.withAlphaComponent(isWindowActive ? 1.0 : 0.88).setFill()
        knobPath.fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class ThemeSegmentedControl: NSSegmentedControl {
    private var hoveredIndex: Int? { didSet { if oldValue != hoveredIndex { needsDisplay = true } } }
    private var pressedIndex: Int? { didSet { if oldValue != pressedIndex { needsDisplay = true } } }
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var isWindowActive = true { didSet { if oldValue != isWindowActive { needsDisplay = true } } }
    override var intrinsicContentSize: NSSize { NSSize(width: CGFloat(segmentCount) * 84, height: 26) }
    override var acceptsFirstResponder: Bool { isEnabled }
    override var mouseDownCanMoveWindow: Bool { false }
    override var focusRingMaskBounds: NSRect { bounds }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(labels: [String]) {
        super.init(frame: .zero)
        segmentCount = labels.count
        trackingMode = .selectOne
        for (index, label) in labels.enumerated() {
            setLabel(label, forSegment: index)
            setWidth(84, forSegment: index)
        }
        focusRingType = .exterior
    }

    required init?(coder: NSCoder) { nil }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }

    override func keyDown(with event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let character = event.charactersIgnoringModifiers?.unicodeScalars.first,
              character.value == NSLeftArrowFunctionKey || character.value == NSRightArrowFunctionKey else {
            super.keyDown(with: event)
            return
        }
        let offset = character.value == NSLeftArrowFunctionKey ? -1 : 1
        selectSegment(selectedSegment + offset)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .activeAlways, .mouseMoved, .mouseEnteredAndExited],
            owner: self, userInfo: nil
        ))
    }

    private func segmentIndex(at point: NSPoint) -> Int? {
        guard bounds.contains(point), segmentCount > 0 else { return nil }
        let width = bounds.width / CGFloat(segmentCount)
        return min(segmentCount - 1, max(0, Int(point.x / width)))
    }

    override func mouseMoved(with event: NSEvent) {
        hoveredIndex = segmentIndex(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) { hoveredIndex = nil; pressedIndex = nil }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        let startIndex = segmentIndex(at: convert(event.locationInWindow, from: nil))
        pressedIndex = startIndex
        var current = startIndex
        if let window {
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                current = segmentIndex(at: convert(next.locationInWindow, from: nil))
                pressedIndex = current
                if next.type == .leftMouseUp { break }
            }
        }
        pressedIndex = nil
        if let current { selectSegment(current) }
    }

    private func selectSegment(_ index: Int) {
        guard isEnabled, (0..<segmentCount).contains(index), index != selectedSegment else { return }
        selectedSegment = index
        if let action { sendAction(action, to: target) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard segmentCount > 0 else { return }
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let outer = bounds.insetBy(dx: 0.5, dy: 0.5)
        let outerPath = NSBezierPath(roundedRect: outer, xRadius: 7, yRadius: 7)

        let bg: NSColor = isLight
            ? palette.surface0.withAlphaComponent(0.75)
            : NSColor.white.withAlphaComponent(0.07)
        let border: NSColor = isLight
            ? palette.border.withAlphaComponent(0.38)
            : NSColor.white.withAlphaComponent(0.12)
        bg.setFill()
        outerPath.fill()
        border.setStroke()
        outerPath.lineWidth = 1
        outerPath.stroke()

        let segWidth = bounds.width / CGFloat(segmentCount)
        let accent = theme.accentColor(windowActive: isWindowActive, appearance: effectiveAppearance)
        for index in 0..<segmentCount {
            let title = label(forSegment: index) ?? ""
            let segRect = NSRect(x: CGFloat(index) * segWidth, y: 0, width: segWidth, height: bounds.height)
            let isSelected = index == selectedSegment
            if isSelected {
                let pillRect = segRect.insetBy(dx: 2.5, dy: 2.5)
                let pill = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
                let fillAlpha: CGFloat = isLight
                    ? (isWindowActive ? 0.22 : 0.14)
                    : (isWindowActive ? 0.28 : 0.18)
                accent.withAlphaComponent(fillAlpha).setFill()
                pill.fill()
                accent.withAlphaComponent(isWindowActive ? 0.52 : 0.30).setStroke()
                pill.lineWidth = 1
                pill.stroke()
            } else if hoveredIndex == index || pressedIndex == index {
                let pillRect = segRect.insetBy(dx: 2.5, dy: 2.5)
                let pill = NSBezierPath(roundedRect: pillRect, xRadius: 5, yRadius: 5)
                let hoverFill: NSColor = isLight
                    ? palette.surface1.withAlphaComponent(pressedIndex == index ? 0.5 : 0.3)
                    : NSColor.white.withAlphaComponent(pressedIndex == index ? 0.10 : 0.05)
                hoverFill.setFill()
                pill.fill()
            }

            let textColor: NSColor
            if isSelected {
                textColor = isLight ? accent : palette.text.withAlphaComponent(isWindowActive ? 1.0 : 0.82)
            } else {
                textColor = palette.subtext.withAlphaComponent(isWindowActive ? 0.92 : 0.72)
            }
            let font = NSFont.systemFont(ofSize: 12, weight: isSelected ? .semibold : .medium)
            let attributed = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: textColor])
            let textSize = attributed.size()
            let textOrigin = NSPoint(x: segRect.midX - textSize.width / 2, y: segRect.midY - textSize.height / 2)
            attributed.draw(at: textOrigin)
        }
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
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius: CGFloat = bounds.height < 36 ? 9 : 12
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        let fillAlpha: CGFloat
        if contrast {
            fillAlpha = isLight ? 0.30 : 0.36
        } else {
            fillAlpha = isLight ? 0.14 : 0.20
        }
        palette.accent.withAlphaComponent(fillAlpha).setFill()
        path.fill()

        if !isLight {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            let sheen = NSGradient(starting: NSColor.white.withAlphaComponent(0.08),
                                   ending: NSColor.white.withAlphaComponent(0.0))
            sheen?.draw(in: NSRect(x: rect.minX, y: rect.midY,
                                   width: rect.width, height: rect.height / 2), angle: -90)
            NSGraphicsContext.restoreGraphicsState()
        }

        let borderAlpha: CGFloat = contrast ? 0.65 : (isLight ? 0.36 : 0.42)
        palette.accent.withAlphaComponent(borderAlpha).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

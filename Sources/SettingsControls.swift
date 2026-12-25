import AppKit
import Carbon.HIToolbox

final class GlassCardView: NSView {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 12 { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

        theme.cardFill(isLight: isLight).setFill()
        path.fill()

        let stroke: NSColor = isLight
            ? palette.border.withAlphaComponent(contrast ? 0.68 : 0.36)
            : NSColor.white.withAlphaComponent(contrast ? 0.28 : 0.10)
        stroke.setStroke()
        path.lineWidth = contrast ? 1.25 : 1
        path.stroke()
    }
}

private extension LauncherTheme {
    func cardFill(isLight: Bool) -> NSColor {
        if self == .system { return .white.withAlphaComponent(isLight ? 0.52 : 0.06) }
        return isLight ? palette.mantle.withAlphaComponent(0.74) : palette.surface0.withAlphaComponent(0.50)
    }

    /// Text for a control on a Settings card. Keeps the fade of an inactive window only as far as it stays readable.
    func readableOnCard(_ color: NSColor, fills: [NSColor], isLight: Bool) -> NSColor {
        let background = ([cardFill(isLight: isLight)] + fills).reduce(SRGBColor(palette.base)) { SRGBColor($1).over($0) }
        return color.readable(on: [background], minimum: DisplayOptions.increaseContrast() ? 7 : 4.5, isLight: isLight)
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

final class ThemePushButton: SettingsButton {
    var theme: LauncherTheme = .system { didSet { needsDisplay = true } }
    var isWindowActive = true { didSet { if oldValue != isWindowActive { needsDisplay = true } } }
    var isAccent = false { didSet { if oldValue != isAccent { needsDisplay = true } } }
    var isCompact = false { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    private var hovered = false { didSet { if oldValue != hovered { needsDisplay = true } } }

    override var title: String {
        didSet { invalidateIntrinsicContentSize(); needsDisplay = true }
    }

    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    private var labelFont: NSFont {
        .systemFont(ofSize: isCompact ? 11.5 : 12, weight: .medium)
    }

    override var intrinsicContentSize: NSSize {
        let size = (title as NSString).size(withAttributes: [.font: labelFont])
        let horizontalPadding: CGFloat = isCompact ? 10 : 13
        let minWidth: CGFloat = isCompact ? 52 : 76
        return NSSize(width: max(minWidth, ceil(size.width) + horizontalPadding * 2),
                      height: isCompact ? 22 : 26)
    }

    init(title: String, isCompact: Bool = false) {
        self.isCompact = isCompact
        super.init(frame: .zero)
        setButtonType(.momentaryPushIn)
        isBordered = false
        self.title = title
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { nil }

    override func accessibilityValue() -> Any? { nil }

    override func drawFocusRingMask() {
        let radius: CGFloat = isCompact ? 6 : 7
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited],
            owner: self, userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius: CGFloat = isCompact ? 6 : 7
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        let fill: NSColor
        let border: NSColor
        let textColor: NSColor
        if isAccent {
            let accent = theme.accentColor(windowActive: isWindowActive, appearance: effectiveAppearance)
            // In dark themes, Increase Contrast needs a weaker fill. Even white text needs that room.
            let fillAlpha: CGFloat = isLight
                ? (isWindowActive ? (isHighlighted ? 0.28 : 0.20) : 0.12)
                : contrast ? (isHighlighted ? 0.18 : 0.14)
                : (isWindowActive ? (isHighlighted ? 0.34 : 0.24) : 0.15)
            fill = accent.withAlphaComponent(fillAlpha)
            border = accent.withAlphaComponent(contrast ? 0.85 : (isWindowActive ? 0.52 : 0.30))
            textColor = theme.selectedPalette.text.withAlphaComponent(isWindowActive ? 1.0 : 0.82)
        } else {
            if isLight {
                let alpha: CGFloat = isHighlighted ? 0.92 : (hovered ? 0.84 : 0.72)
                fill = palette.surface0.withAlphaComponent(alpha)
                border = palette.border.withAlphaComponent(contrast ? 0.72 : (hovered || isHighlighted ? 0.58 : 0.40))
            } else {
                let alpha: CGFloat = isHighlighted ? (contrast ? 0.12 : 0.16) : (hovered ? (contrast ? 0.10 : 0.12) : 0.08)
                fill = NSColor.white.withAlphaComponent(alpha)
                border = NSColor.white.withAlphaComponent(contrast ? 0.38 : (hovered || isHighlighted ? 0.26 : 0.15))
            }
            textColor = palette.text.withAlphaComponent(isEnabled ? (isWindowActive ? 1.0 : 0.78) : 0.45)
        }

        fill.setFill()
        path.fill()
        border.setStroke()
        path.lineWidth = contrast ? 1.25 : 1
        path.stroke()

        let readable = isEnabled ? theme.readableOnCard(textColor, fills: [fill], isLight: isLight) : textColor
        let attributed = NSAttributedString(string: title, attributes: [.font: labelFont, .foregroundColor: readable])
        let textSize = attributed.size()
        let textOrigin = NSPoint(x: bounds.midX - textSize.width / 2, y: bounds.midY - textSize.height / 2)
        attributed.draw(at: textOrigin)
    }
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

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let trackRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius = trackRect.height / 2
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: radius, yRadius: radius)

        if isOn {
            let activeFill = theme.accentColor(windowActive: isWindowActive, appearance: effectiveAppearance)
            activeFill.setFill()
            trackPath.fill()
            if contrast {
                palette.accentText.setStroke()
                trackPath.lineWidth = 1.25
                trackPath.stroke()
            }
        } else {
            let offFill: NSColor = isLight
                ? palette.surface1.withAlphaComponent(isWindowActive ? 0.78 : 0.55)
                : NSColor.white.withAlphaComponent(isWindowActive ? 0.16 : 0.10)
            offFill.setFill()
            trackPath.fill()
            let stroke: NSColor = isLight
                ? palette.border.withAlphaComponent(contrast ? 0.78 : 0.35)
                : NSColor.white.withAlphaComponent(contrast ? 0.42 : 0.10)
            stroke.setStroke()
            trackPath.lineWidth = contrast ? 1.25 : 1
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
    private var slide: (position: CGFloat, velocity: CGFloat)?
    private var slideLink: CADisplayLink?
    /// Where the pill is, in segments. Follows the selection directly unless it is sliding.
    var slidePosition: CGFloat { slide?.position ?? CGFloat(selectedSegment) }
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
        let slides = window != nil && !DisplayOptions.reduceMotion()
        // A new choice in the middle of a slide carries on from where the pill is, at its current speed.
        if slides { slide = slide ?? (CGFloat(selectedSegment), 0) }
        selectedSegment = index
        if let action { sendAction(action, to: target) }
        // Started last, so the work above can't eat the first frames.
        if slides, slideLink == nil {
            slideLink = displayLink(target: self, selector: #selector(slideFrame(_:)))
            slideLink?.add(to: .main, forMode: .common)
        }
    }

    @objc private func slideFrame(_ link: CADisplayLink) {
        advanceSlide(by: min(link.targetTimestamp - link.timestamp, 1.0 / 30))
    }

    /// One step of a critically damped spring: quick start, soft landing, no overshoot.
    func advanceSlide(by time: CGFloat) {
        guard let current = slide else { return }
        let speed: CGFloat = 20, goal = CGFloat(selectedSegment)
        let distance = current.position - goal
        let push = current.velocity + speed * distance
        let decay = exp(-speed * time)
        let next = (position: goal + (distance + push * time) * decay,
                    velocity: (current.velocity - speed * push * time) * decay)
        if DisplayOptions.reduceMotion() || (abs(next.position - goal) < 0.002 && abs(next.velocity) < 0.05) {
            slide = nil
            slideLink?.invalidate()
            slideLink = nil
        } else {
            slide = next
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard segmentCount > 0 else { return }
        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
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
        func pillPath(at position: CGFloat) -> NSBezierPath {
            let rect = NSRect(x: position * segWidth, y: 0, width: segWidth, height: bounds.height).insetBy(dx: 2.5, dy: 2.5)
            return NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5)
        }
        let pill = pillPath(at: slidePosition)
        let outsidePill = NSBezierPath(rect: bounds)
        outsidePill.append(pill)
        outsidePill.windingRule = .evenOdd

        // Everything that isn't selected is drawn around the pill, so a label changes exactly where the pill's edge passes.
        NSGraphicsContext.saveGraphicsState()
        outsidePill.addClip()
        for index in 0..<segmentCount {
            var fills = [bg]
            if index != selectedSegment, hoveredIndex == index || pressedIndex == index {
                let hoverFill: NSColor = isLight
                    ? palette.surface1.withAlphaComponent(pressedIndex == index ? 0.5 : 0.3)
                    : NSColor.white.withAlphaComponent(pressedIndex == index ? 0.10 : 0.05)
                fills.append(hoverFill)
                hoverFill.setFill()
                pillPath(at: CGFloat(index)).fill()
            }
            drawLabel(index, color: palette.subtext.withAlphaComponent(isWindowActive ? 1.0 : 0.72),
                      weight: .medium, fills: fills, isLight: isLight)
        }
        if selectedSegment >= 0, isWindowActive, !contrast {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(isLight ? 0.16 : 0.34)
            shadow.shadowBlurRadius = 3
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.set()
            NSColor.black.setFill()
            pill.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        guard selectedSegment >= 0 else { return }

        let accent = theme.accentColor(windowActive: isWindowActive, appearance: effectiveAppearance)
        let fillAlpha: CGFloat = isLight
            ? (isWindowActive ? 0.22 : 0.14)
            : contrast ? 0.10 : (isWindowActive ? 0.28 : 0.18)
        let pillFill = accent.withAlphaComponent(fillAlpha)
        var fills = [bg, pillFill]
        NSGraphicsContext.saveGraphicsState()
        pill.addClip()
        pillFill.setFill()
        pill.fill()
        if isWindowActive, !contrast {
            // A soft shine on the top half, like the selected row in the launcher.
            let shine = NSColor.white.withAlphaComponent(isLight ? 0.34 : 0.10)
            NSGradient(starting: shine, ending: .white.withAlphaComponent(0))?
                .draw(in: NSRect(x: pill.bounds.minX, y: isFlipped ? pill.bounds.minY : pill.bounds.midY,
                                 width: pill.bounds.width, height: pill.bounds.height / 2), angle: isFlipped ? 90 : -90)
            if !isLight { fills.append(NSColor.white.withAlphaComponent(0.05)) }
        }
        for index in 0..<segmentCount {
            drawLabel(index, color: theme.selectedPalette.text.withAlphaComponent(isWindowActive ? 1.0 : 0.82),
                      weight: .semibold, fills: fills, isLight: isLight)
        }
        NSGraphicsContext.restoreGraphicsState()
        accent.withAlphaComponent(contrast ? 0.85 : (isWindowActive ? 0.52 : 0.30)).setStroke()
        pill.lineWidth = contrast ? 1.25 : 1
        pill.stroke()
    }

    private func drawLabel(_ index: Int, color: NSColor, weight: NSFont.Weight, fills: [NSColor], isLight: Bool) {
        let segWidth = bounds.width / CGFloat(segmentCount)
        let attributed = NSAttributedString(string: label(forSegment: index) ?? "", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: weight),
            .foregroundColor: theme.readableOnCard(color, fills: fills, isLight: isLight)
        ])
        let size = attributed.size()
        attributed.draw(at: NSPoint(x: (CGFloat(index) + 0.5) * segWidth - size.width / 2, y: bounds.midY - size.height / 2))
    }
}

final class ThemeSwatchButton: SettingsButton {
    let themeOption: LauncherTheme
    var onMoveSelection: ((Int) -> Void)?
    var activeTheme: LauncherTheme = .system { didSet { updateCaption(); needsDisplay = true } }
    var isWindowActive = true { didSet { if oldValue != isWindowActive { needsDisplay = true } } }
    var isChosen: Bool {
        get { state == .on }
        set {
            state = newValue ? .on : .off
            updateCaption()
        }
    }
    private var hovered = false { didSet { needsDisplay = true } }
    private let caption = NSTextField(labelWithString: "")

    // The swatch artwork is drawn from the bottom edge.
    override var isFlipped: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, isEnabled, let superview else { return nil }
        return bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            if event.keyCode == UInt16(kVK_LeftArrow) {
                onMoveSelection?(-1)
                return
            }
            if event.keyCode == UInt16(kVK_RightArrow) {
                onMoveSelection?(1)
                return
            }
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        var inside = true
        if let window {
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                inside = bounds.contains(convert(next.locationInWindow, from: nil))
                if next.type == .leftMouseUp { break }
            }
        }
        if inside, let action {
            sendAction(action, to: target)
        }
    }

    init(theme: LauncherTheme) {
        self.themeOption = theme
        super.init(frame: .zero)
        setButtonType(.radio)
        title = theme.title
        focusRingType = .exterior
        caption.stringValue = theme.title
        caption.font = .systemFont(ofSize: 11, weight: .medium)
        caption.alignment = .center
        caption.translatesAutoresizingMaskIntoConstraints = false
        caption.setAccessibilityElement(false)
        addSubview(caption)
        setAccessibilityElement(true)
        setAccessibilityLabel("\(theme.title) theme")
        setAccessibilityRole(.radioButton)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 54),
            heightAnchor.constraint(equalToConstant: 48),
            caption.centerXAnchor.constraint(equalTo: centerXAnchor),
            caption.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        updateCaption()
    }

    required init?(coder: NSCoder) { nil }

    private func updateCaption() {
        let palette = activeTheme.palette
        caption.textColor = isChosen ? palette.text : palette.muted
        caption.font = .systemFont(ofSize: 11, weight: isChosen ? .semibold : .medium)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        let swatchRect = NSRect(x: 7, y: 18, width: 40, height: 25)
        let path = NSBezierPath(roundedRect: swatchRect, xRadius: 7, yRadius: 7)

        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        if themeOption == .system {
            NSColor(srgbRed: 0.94, green: 0.95, blue: 0.97, alpha: 1).setFill()
            swatchRect.fill()
            let darkHalf = NSBezierPath()
            darkHalf.move(to: NSPoint(x: swatchRect.maxX, y: swatchRect.maxY))
            darkHalf.line(to: NSPoint(x: swatchRect.maxX, y: swatchRect.minY))
            darkHalf.line(to: NSPoint(x: swatchRect.minX, y: swatchRect.minY))
            darkHalf.close()
            NSColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 1).setFill()
            darkHalf.fill()
        } else {
            let p = themeOption.palette
            p.base.setFill()
            swatchRect.fill()
            let band = NSRect(x: swatchRect.minX, y: swatchRect.minY,
                              width: swatchRect.width, height: swatchRect.height * 0.36)
            p.surface0.withAlphaComponent(0.55).setFill()
            band.fill()
            p.accent.setFill()
            NSBezierPath(ovalIn: NSRect(x: swatchRect.maxX - 9, y: swatchRect.maxY - 9, width: 5, height: 5)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        let activePalette = activeTheme.palette
        let isLight = activeTheme.resolvedIsLight(for: effectiveAppearance)
        let ringColor = activeTheme.accentColor(windowActive: isWindowActive, appearance: effectiveAppearance)
        if isChosen {
            let outer = NSBezierPath(roundedRect: swatchRect.insetBy(dx: -2, dy: -2), xRadius: 8.5, yRadius: 8.5)
            ringColor.withAlphaComponent(isWindowActive ? 0.28 : 0.16).setStroke()
            outer.lineWidth = 3.5
            outer.stroke()

            let ring = NSBezierPath(roundedRect: swatchRect.insetBy(dx: -0.5, dy: -0.5), xRadius: 7.5, yRadius: 7.5)
            ringColor.setStroke()
            ring.lineWidth = 1.8
            ring.stroke()
        } else {
            let contrast = DisplayOptions.increaseContrast()
            let border = NSBezierPath(roundedRect: swatchRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6.5, yRadius: 6.5)
            let strokeColor: NSColor = isLight
                ? activePalette.border.withAlphaComponent(contrast ? 0.80 : (hovered ? 0.72 : 0.45))
                : NSColor.white.withAlphaComponent(contrast ? 0.42 : (hovered ? 0.34 : 0.16))
            strokeColor.setStroke()
            border.lineWidth = contrast ? 1.25 : 1
            border.stroke()
        }
    }
}

final class VersionPillView: NSView {
    private let label = NSTextField(labelWithString: "")
    var theme: LauncherTheme = .system { didSet { updateStyle() } }

    init(_ version: String) {
        super.init(frame: .zero)
        label.stringValue = version
        label.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            trailingAnchor.constraint(equalTo: label.trailingAnchor, constant: 7),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: 2)
        ])
        updateStyle()
    }

    required init?(coder: NSCoder) { nil }

    private func updateStyle() {
        label.textColor = theme.palette.muted
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let contrast = DisplayOptions.increaseContrast()
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        let fill: NSColor = isLight
            ? theme.palette.surface0.withAlphaComponent(0.6)
            : NSColor.white.withAlphaComponent(0.08)
        let stroke: NSColor = isLight
            ? theme.palette.border.withAlphaComponent(contrast ? 0.76 : 0.4)
            : NSColor.white.withAlphaComponent(contrast ? 0.38 : 0.14)
        fill.setFill()
        path.fill()
        stroke.setStroke()
        path.lineWidth = contrast ? 1.25 : 1
        path.stroke()
    }
}

final class AccentSliderCell: NSSliderCell {
    var theme: LauncherTheme = .system
    var isWindowActive = true

    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let palette = theme.palette
        let effective = controlView?.effectiveAppearance ?? .currentDrawing()
        let isLight = theme.resolvedIsLight(for: effective)
        let contrast = DisplayOptions.increaseContrast()
        let barHeight: CGFloat = 4.5
        let barRect = NSRect(x: rect.minX, y: rect.midY - barHeight / 2, width: rect.width, height: barHeight)
        let trackPath = NSBezierPath(roundedRect: barRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        let trackColor: NSColor = isLight
            ? palette.surface1.withAlphaComponent(contrast ? 0.95 : 0.75)
            : NSColor.white.withAlphaComponent(contrast ? 0.28 : 0.14)
        trackColor.setFill()
        trackPath.fill()
        if contrast {
            (isLight ? palette.border : NSColor.white.withAlphaComponent(0.35)).setStroke()
            trackPath.lineWidth = 0.75
            trackPath.stroke()
        }

        let range = max(maxValue - minValue, 0.0001)
        let fraction = CGFloat(min(1, max(0, (doubleValue - minValue) / range)))
        let fillWidth = max(barHeight, barRect.width * fraction)
        let fillRect = NSRect(x: barRect.minX, y: barRect.minY, width: fillWidth, height: barHeight)
        let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        theme.accentColor(windowActive: isWindowActive, appearance: effective).setFill()
        fillPath.fill()
    }

    override func drawKnob(_ knobRect: NSRect) {
        let side: CGFloat = 14
        let circle = NSRect(x: knobRect.midX - side / 2, y: knobRect.midY - side / 2, width: side, height: side)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: circle).fill()
        NSGraphicsContext.restoreGraphicsState()

        NSColor.black.withAlphaComponent(DisplayOptions.increaseContrast() ? 0.35 : 0.12).setStroke()
        let border = NSBezierPath(ovalIn: circle.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = DisplayOptions.increaseContrast() ? 1.25 : 0.75
        border.stroke()
    }
}

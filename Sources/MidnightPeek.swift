import AppKit

final class MidnightPeek: NSView {
    var theme: LauncherTheme = .system {
        didSet { needsDisplay = true }
    }

    private var gaze = NSPoint.zero
    private var duck: CGFloat = 0
    private var reach: CGFloat = 0
    override var isFlipped: Bool { true }

    override func mouseMoved(with event: NSEvent) {
        guard !DisplayOptions.reduceMotion() else { resetGaze(); return }
        let pointer = convert(event.locationInWindow, from: nil)
        let direction = NSPoint(x: pointer.x - bounds.midX, y: pointer.y - bounds.height * 0.62)
        let nextGaze = Self.eyeOffset(toward: direction)
        let pose = Self.pose(at: hypot(direction.x, direction.y) / max(bounds.width, 1))
        guard nextGaze != gaze || pose.duck != duck || pose.reach != reach else { return }
        gaze = nextGaze
        duck = pose.duck
        reach = pose.reach
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { resetGaze() }

    func resetGaze() {
        gaze = .zero
        duck = 0
        reach = 0
        needsDisplay = true
    }

    static func pose(at distance: CGFloat) -> (duck: CGFloat, reach: CGFloat) {
        func closeness(outer: CGFloat, inner: CGFloat) -> CGFloat {
            let t = min(1, max(0, (outer - distance) / (outer - inner)))
            return t * t * (3 - 2 * t)
        }
        return (closeness(outer: 1.15, inner: 0.40), closeness(outer: 0.55, inner: 0.14))
    }

    static func eyeOffset(toward pointer: NSPoint) -> NSPoint {
        let distance = hypot(pointer.x, pointer.y)
        let scale = 23 / max(distance, 18)
        return NSPoint(x: pointer.x * scale, y: pointer.y * scale)
    }

    /// Template menu-bar icon matching the Midnight Peek app icon silhouette (22×18 full-height).
    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: true) { _ in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }

            let leftX: CGFloat = 1.0
            let rightX: CGFloat = 21.0
            let topY: CGFloat = 1.0
            let bottomY: CGFloat = 13.4
            let width = rightX - leftX
            let height = bottomY - topY

            func pt(_ nx: CGFloat, _ ny: CGFloat) -> NSPoint {
                NSPoint(x: leftX + width * (nx / 1_000), y: topY + height * (ny / 1_000))
            }

            let cat = NSBezierPath()
            cat.windingRule = .evenOdd
            cat.move(to: pt(40, 1_000))
            cat.curve(to: pt(118, 725), controlPoint1: pt(58, 885), controlPoint2: pt(88, 795))
            cat.curve(to: pt(222, 0), controlPoint1: pt(105, 410), controlPoint2: pt(148, 0))
            cat.curve(to: pt(392, 305), controlPoint1: pt(275, 0), controlPoint2: pt(352, 185))
            cat.curve(to: pt(608, 305), controlPoint1: pt(458, 250), controlPoint2: pt(542, 250))
            cat.curve(to: pt(778, 0), controlPoint1: pt(648, 185), controlPoint2: pt(725, 0))
            cat.curve(to: pt(882, 725), controlPoint1: pt(852, 0), controlPoint2: pt(895, 410))
            cat.curve(to: pt(960, 1_000), controlPoint1: pt(912, 795), controlPoint2: pt(942, 885))
            cat.close()

            let eyeDiameter = width * 0.175
            let eyeCenterY = topY + height * 0.66
            for cx: CGFloat in [0.355, 0.645] {
                let ex = leftX + width * cx - eyeDiameter / 2
                cat.appendOval(in: NSRect(x: ex, y: eyeCenterY - eyeDiameter / 2,
                                          width: eyeDiameter, height: eyeDiameter))
            }
            NSColor.black.setFill()
            cat.fill()

            let ledge = NSBezierPath(roundedRect: NSRect(x: 0.8, y: 14.9, width: 20.4, height: 2.1),
                                     xRadius: 1.05, yRadius: 1.05)
            ledge.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Psst"
        return image
    }

    /// Small themed Midnight Peek tile icon for the Psst Settings search result row.
    static func settingsRowIcon(theme: LauncherTheme) -> NSImage {
        NSImage(size: NSSize(width: 30, height: 30), flipped: true) { rect in
            let view = MidnightPeek(frame: rect)
            view.theme = theme
            view.draw(rect)
            return true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = AffineTransform(scaleByX: bounds.width / 1_000, byY: bounds.height / 1_000)
        (transform as NSAffineTransform).concat()

        let palette = theme.palette
        let isLight = theme.resolvedIsLight(for: effectiveAppearance)
        let skyBase = isLight ? palette.surface0 : palette.mantle
        let highlight = skyBase.blended(withFraction: isLight ? 0.24 : 0.34, of: palette.accent) ?? skyBase
        let ink = isLight ? palette.text : palette.mantle
        let face = isLight ? palette.base : palette.text
        let tile = NSBezierPath(roundedRect: NSRect(x: 28, y: 28, width: 944, height: 944),
                                xRadius: 273, yRadius: 273)
        tile.addClip()
        NSGradient(starting: highlight, ending: skyBase)?
            .draw(from: NSPoint(x: 0, y: 28), to: NSPoint(x: 0, y: 420), options: [.drawsAfterEndingLocation])

        NSGraphicsContext.saveGraphicsState()
        (AffineTransform(translationByX: 0, byY: 235 * duck) as NSAffineTransform).concat()
        let cat = NSBezierPath()
        cat.move(to: NSPoint(x: 135, y: 718))
        cat.curve(to: NSPoint(x: 183, y: 620), controlPoint1: NSPoint(x: 147, y: 677),
                  controlPoint2: NSPoint(x: 165, y: 642))
        cat.curve(to: NSPoint(x: 249, y: 396), controlPoint1: NSPoint(x: 177, y: 511),
                  controlPoint2: NSPoint(x: 202, y: 389))
        cat.curve(to: NSPoint(x: 394, y: 503), controlPoint1: NSPoint(x: 281, y: 391),
                  controlPoint2: NSPoint(x: 358, y: 454))
        cat.curve(to: NSPoint(x: 612, y: 503), controlPoint1: NSPoint(x: 452, y: 477),
                  controlPoint2: NSPoint(x: 550, y: 477))
        cat.curve(to: NSPoint(x: 754, y: 396), controlPoint1: NSPoint(x: 645, y: 454),
                  controlPoint2: NSPoint(x: 723, y: 389))
        cat.curve(to: NSPoint(x: 817, y: 620), controlPoint1: NSPoint(x: 800, y: 389),
                  controlPoint2: NSPoint(x: 824, y: 511))
        cat.curve(to: NSPoint(x: 865, y: 718), controlPoint1: NSPoint(x: 836, y: 642),
                  controlPoint2: NSPoint(x: 856, y: 683))
        cat.close()
        face.setFill()
        cat.fill()

        for x: CGFloat in [370, 630] {
            let eye = NSRect(x: x - 53 + gaze.x, y: 649 - 53 + gaze.y * 0.55, width: 106, height: 106)
            ink.setFill()
            NSBezierPath(ovalIn: eye).fill()
            face.setFill()
            NSBezierPath(ovalIn: NSRect(x: eye.minX + 23, y: eye.minY + 16, width: 26, height: 26)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        if reach > 0 {
            let baseX = 500 + gaze.x * 4
            let tip = NSPoint(x: baseX + gaze.x * 6 * reach, y: 792 - (290 - gaze.y * 2) * reach)
            let arm = NSBezierPath()
            arm.move(to: NSPoint(x: baseX, y: 792))
            arm.line(to: tip)
            arm.lineWidth = 94
            arm.lineCapStyle = .round
            face.setStroke()
            arm.stroke()
            let pads = ink.withAlphaComponent(0.38)
            pads.setFill()
            for offset: CGFloat in [-24, 0, 24] {
                NSBezierPath(ovalIn: NSRect(x: tip.x + offset - 8, y: tip.y - 28, width: 16, height: 19)).fill()
            }
        }

        let ledge = NSRect(x: 28, y: 718, width: 944, height: 254)
        NSGradient(starting: highlight, ending: palette.base)?.draw(in: ledge, angle: 90)
        palette.accent.setFill()
        NSBezierPath(rect: NSRect(x: 28, y: 718, width: 944, height: 11)).fill()
        palette.accent.setStroke()
        tile.lineWidth = 24
        tile.stroke()
    }
}

final class MidnightPeekMark: LauncherButton {
    var theme: LauncherTheme = .system {
        didSet { needsDisplay = true }
    }

    private var hovered = false {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Open Psst Settings (⌘,)"
        setAccessibilityLabel("Open Psst Settings")
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func mouseDown(with event: NSEvent) {
        if let action { sendAction(action, to: target) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        let side = min(bounds.width, bounds.height)
        let dx = (bounds.width - side) / 2
        let dy = (bounds.height - side) / 2
        (AffineTransform(translationByX: dx, byY: dy) as NSAffineTransform).concat()
        (AffineTransform(scaleByX: side / 1_000, byY: side / 1_000) as NSAffineTransform).concat()
        // Re-center and slightly enlarge the silhouette (original y: 315...790 -> optical center y: 500).
        (AffineTransform(translationByX: 500, byY: 500) as NSAffineTransform).concat()
        (AffineTransform(scaleByX: 1.18, byY: 1.18) as NSAffineTransform).concat()
        (AffineTransform(translationByX: -500, byY: -552) as NSAffineTransform).concat()

        let palette = theme.palette
        let fill = (hovered ? palette.text : palette.subtext).withAlphaComponent(hovered ? 0.92 : 0.72)
        let cat = NSBezierPath()
        cat.move(to: NSPoint(x: 90, y: 790))
        cat.curve(to: NSPoint(x: 155, y: 650), controlPoint1: NSPoint(x: 105, y: 730),
                  controlPoint2: NSPoint(x: 130, y: 685))
        cat.curve(to: NSPoint(x: 235, y: 315), controlPoint1: NSPoint(x: 145, y: 500),
                  controlPoint2: NSPoint(x: 175, y: 305))
        cat.curve(to: NSPoint(x: 395, y: 470), controlPoint1: NSPoint(x: 275, y: 310),
                  controlPoint2: NSPoint(x: 355, y: 400))
        cat.curve(to: NSPoint(x: 605, y: 470), controlPoint1: NSPoint(x: 455, y: 440),
                  controlPoint2: NSPoint(x: 545, y: 440))
        cat.curve(to: NSPoint(x: 765, y: 315), controlPoint1: NSPoint(x: 645, y: 400),
                  controlPoint2: NSPoint(x: 725, y: 310))
        cat.curve(to: NSPoint(x: 845, y: 650), controlPoint1: NSPoint(x: 825, y: 305),
                  controlPoint2: NSPoint(x: 855, y: 500))
        cat.curve(to: NSPoint(x: 910, y: 790), controlPoint1: NSPoint(x: 870, y: 685),
                  controlPoint2: NSPoint(x: 895, y: 735))
        cat.close()
        fill.setFill()
        cat.fill()

        let eyeColor = theme.resolvedIsLight(for: effectiveAppearance) ? palette.base : palette.mantle
        eyeColor.setFill()
        for x: CGFloat in [365, 635] {
            NSBezierPath(ovalIn: NSRect(x: x - 62, y: 615, width: 124, height: 124)).fill()
        }
    }
}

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
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { resetGaze(); return }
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

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = AffineTransform(scaleByX: bounds.width / 1_000, byY: bounds.height / 1_000)
        (transform as NSAffineTransform).concat()

        let colors = theme.colors
        let glass = colors.glass ?? colors.base
        let highlight = glass.blended(withFraction: 0.32, of: colors.accent) ?? glass
        let ink = theme == .latte ? colors.text : colors.base
        let face = theme == .latte ? colors.base : colors.text
        let tile = NSBezierPath(roundedRect: NSRect(x: 28, y: 28, width: 944, height: 944),
                                xRadius: 273, yRadius: 273)
        tile.addClip()
        NSGradient(starting: highlight, ending: glass)?
            .draw(from: NSPoint(x: 0, y: 28), to: NSPoint(x: 0, y: 360), options: [.drawsAfterEndingLocation])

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
        NSGradient(starting: highlight, ending: colors.base)?.draw(in: ledge, angle: 90)
        colors.accent.setFill()
        NSBezierPath(rect: NSRect(x: 28, y: 718, width: 944, height: 11)).fill()
        colors.accent.setStroke()
        tile.lineWidth = 24
        tile.stroke()
    }
}

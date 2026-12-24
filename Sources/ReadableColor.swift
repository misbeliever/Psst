import AppKit

/// The macOS accessibility display settings Psst follows. Tests replace them.
enum DisplayOptions {
    static var increaseContrast: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    static var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var reduceTransparency: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
}

/// A plain sRGB colour for contrast maths. System colours resolve in the current drawing appearance.
struct SRGBColor: Hashable {
    var red, green, blue, alpha: Double

    init(_ color: NSColor) {
        let color = color.usingColorSpace(.sRGB) ?? .black
        (red, green, blue, alpha) = (color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent)
    }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

    /// This colour painted on an opaque background.
    func over(_ background: SRGBColor, alpha extra: Double = 1) -> SRGBColor {
        var result = background
        let amount = alpha * extra
        result.red += (red - background.red) * amount
        result.green += (green - background.green) * amount
        result.blue += (blue - background.blue) * amount
        return result
    }

    /// WCAG contrast ratio, from 1 to 21. Text this small needs at least 4.5.
    func contrast(on background: SRGBColor) -> Double {
        let first = over(background).luminance, second = background.luminance
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    private var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

extension NSColor {
    /// The same colour when it is readable on every background, otherwise the closest darker or lighter one that is.
    func readable(on backgrounds: [SRGBColor], minimum: Double, isLight: Bool) -> NSColor {
        let original = SRGBColor(self)
        func passes(_ color: SRGBColor) -> Bool { backgrounds.allSatisfy { color.contrast(on: $0) >= minimum } }
        guard !passes(original), let first = backgrounds.first else { return self }
        let solid = original.over(first)
        let end = SRGBColor(isLight ? .black : .white)
        for step in 1..<25 {
            let candidate = end.over(solid, alpha: Double(step) / 25)
            if passes(candidate) { return candidate.nsColor }
        }
        return end.nsColor
    }
}

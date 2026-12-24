import AppKit

struct ThemePalette {
    let base: NSColor
    let mantle: NSColor
    let surface0: NSColor
    let surface1: NSColor
    let border: NSColor
    var text: NSColor
    var subtext: NSColor
    var muted: NSColor
    /// Fills, borders and the caret. Use accentText for letters.
    var accent: NSColor
    var green: NSColor
    let isLight: Bool
    var accentText: NSColor

    init(base: NSColor, mantle: NSColor, surface0: NSColor, surface1: NSColor, border: NSColor, text: NSColor,
         subtext: NSColor, muted: NSColor, accent: NSColor, green: NSColor, isLight: Bool) {
        (self.base, self.mantle, self.surface0, self.surface1, self.border) = (base, mantle, surface0, surface1, border)
        (self.text, self.subtext, self.muted, self.accent, self.green) = (text, subtext, muted, accent, green)
        self.isLight = isLight
        accentText = accent
    }

    /// Makes every text colour readable on the surfaces it is drawn on: 4.5:1, or 7:1 with Increase Contrast.
    /// Translucent glass also shows the wallpaper, so this holds exactly only for solid surfaces.
    func readable(isLight: Bool, increaseContrast: Bool, onSelection: Bool = false) -> ThemePalette {
        let white = SRGBColor(.white), accentFill = SRGBColor(accent), base = SRGBColor(self.base)
        // Drawing code replaces this colour's own alpha, so it is only the hue here.
        var surface = SRGBColor(surface0)
        surface.alpha = 1
        let footer = SRGBColor(mantle).over(base, alpha: 0.42)
        // Keycaps, the version label and segments, in the launcher and on a Settings card.
        let card = isLight ? SRGBColor(mantle).over(base, alpha: 0.74) : surface.over(base, alpha: 0.5)
        let chip = isLight ? surface.over(card, alpha: 0.75) : white.over(card, alpha: 0.08)

        let minimum = increaseContrast ? 7.0 : 4.5
        func fix(_ color: NSColor, _ backgrounds: [SRGBColor], _ minimum: Double) -> NSColor {
            color.readable(on: backgrounds, minimum: minimum, isLight: isLight)
        }
        var result = self
        if onSelection {
            var row = accentFill.over(base, alpha: LauncherTheme.selectionAlpha(isLight: isLight))
            // Increase Contrast drops the shine and the badge fill in dark themes. Even white text needs that room.
            if !isLight, !increaseContrast { row = white.over(row, alpha: LauncherTheme.selectionSheen) }
            let badge = isLight ? accentFill.over(row, alpha: 0.16) : white.over(row, alpha: increaseContrast ? 0 : 0.11)
            let segment = accentFill.over(chip, alpha: isLight ? 0.22 : 0.28)
            result.text = fix(text, [row, badge, segment], minimum)
            result.subtext = fix(subtext, [row], minimum)
            result.muted = result.subtext
            result.accentText = fix(accent, isLight ? [row, badge] : [row], minimum)
            result.green = fix(green, [row], increaseContrast ? 4.5 : 3)
        } else {
            let accentChip = accentFill.over(footer, alpha: isLight ? 0.16 : 0.22)
            result.text = fix(text, [base, footer, card], minimum)
            result.subtext = fix(subtext, [base, footer, card, chip], minimum)
            result.muted = fix(muted, [base, card, chip], minimum)
            result.accentText = fix(accent, [base, footer, accentChip], minimum)
            // Not text, so 3:1 is enough.
            result.green = fix(green, [base, card], increaseContrast ? 4.5 : 3)
        }
        return result
    }
}

enum LauncherTheme: String, CaseIterable {
    case system, latte, frappe, macchiato, mocha

    var title: String { self == .frappe ? "Frappé" : rawValue.capitalized }

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .latte: NSAppearance(named: .aqua)
        case .frappe, .macchiato, .mocha: NSAppearance(named: .darkAqua)
        }
    }

    static func selectionAlpha(isLight: Bool) -> Double { isLight ? 0.14 : 0.20 }
    static let selectionSheen = 0.08

    // Colours are read on every draw, so the readable versions are kept until something they depend on changes.
    private struct PaletteKey: Hashable {
        let theme: LauncherTheme, increaseContrast, onSelection: Bool
        var appearance: NSAppearance.Name?
        var accent: SRGBColor?
    }
    private static var paletteCache: [PaletteKey: ThemePalette] = [:]
    static func forgetPalettes() { paletteCache = [:] }

    var palette: ThemePalette { readablePalette(onSelection: false) }
    /// The same theme for text on the selected row, which has a tinted background.
    var selectedPalette: ThemePalette { readablePalette(onSelection: true) }

    private func readablePalette(onSelection: Bool) -> ThemePalette {
        let key = PaletteKey(theme: self, increaseContrast: DisplayOptions.increaseContrast(), onSelection: onSelection)
        if let cached = Self.paletteCache[key] { return cached }
        var palette = tokens
        if self == .system {
            // Resolved when drawn, so text follows light and dark mode and the accent colour.
            func dynamic(_ color: KeyPath<ThemePalette, NSColor>) -> NSColor {
                NSColor(name: nil) { appearance in systemPalette(for: appearance, key: key)[keyPath: color] }
            }
            palette.text = dynamic(\.text)
            palette.subtext = dynamic(\.subtext)
            palette.muted = dynamic(\.muted)
            palette.green = dynamic(\.green)
            palette.accentText = dynamic(\.accentText)
        } else {
            palette = palette.readable(isLight: palette.isLight, increaseContrast: key.increaseContrast, onSelection: onSelection)
        }
        Self.paletteCache[key] = palette
        return palette
    }

    private func systemPalette(for appearance: NSAppearance, key: PaletteKey) -> ThemePalette {
        var result = tokens
        appearance.performAsCurrentDrawingAppearance {
            var key = key
            key.appearance = appearance.name
            key.accent = SRGBColor(.controlAccentColor)
            if let cached = Self.paletteCache[key] { result = cached; return }
            result = tokens.readable(isLight: resolvedIsLight(for: appearance), increaseContrast: key.increaseContrast,
                                     onSelection: key.onSelection)
            // As in macOS lists, the second line of the selected row is as strong as the first.
            if key.onSelection { result.subtext = result.text }
            // System colours must be resolved here, while this appearance is current.
            for color in [\ThemePalette.text, \.subtext, \.muted, \.green, \.accentText] {
                result[keyPath: color] = SRGBColor(result[keyPath: color]).nsColor
            }
            Self.paletteCache[key] = result
        }
        return result
    }

    // quaternaryLabelColor as a visual effect view draws it. Elsewhere that colour is translucent black or white,
    // which turns solid when a drawing method sets its alpha.
    private static let systemSurface = NSColor(name: nil) { appearance in
        LauncherTheme.system.resolvedIsLight(for: appearance) ? .rgb(0xe6e6e6) : .rgb(0x232323)
    }

    // Official Catppuccin palette tokens from https://catppuccin.com/palette/
    var tokens: ThemePalette {
        switch self {
        case .system:
            ThemePalette(
                base: .windowBackgroundColor,
                mantle: .controlBackgroundColor,
                surface0: Self.systemSurface,
                surface1: Self.systemSurface,
                border: .separatorColor,
                text: .labelColor,
                subtext: .secondaryLabelColor,
                muted: .secondaryLabelColor,
                accent: .controlAccentColor,
                green: .systemGreen,
                isLight: false
            )
        case .latte:
            ThemePalette(
                base: .rgb(0xeff1f5),
                mantle: .rgb(0xe6e9ef),
                surface0: .rgb(0xccd0da),
                surface1: .rgb(0xbcc0cc),
                border: .rgb(0x9ca0b0),
                text: .rgb(0x4c4f69),
                subtext: .rgb(0x5c5f77),
                muted: .rgb(0x6c6f85),
                accent: .rgb(0x8839ef),
                green: .rgb(0x40a02b),
                isLight: true
            )
        case .frappe:
            ThemePalette(
                base: .rgb(0x303446),
                mantle: .rgb(0x292c3c),
                surface0: .rgb(0x414559),
                surface1: .rgb(0x51576d),
                border: .rgb(0x737994),
                text: .rgb(0xc6d0f5),
                subtext: .rgb(0xb5bfe2),
                muted: .rgb(0xa5adce),
                accent: .rgb(0x81c8be),
                green: .rgb(0xa6d189),
                isLight: false
            )
        case .macchiato:
            ThemePalette(
                base: .rgb(0x24273a),
                mantle: .rgb(0x1e2030),
                surface0: .rgb(0x363a4f),
                surface1: .rgb(0x494d64),
                border: .rgb(0x6e738d),
                text: .rgb(0xcad3f5),
                subtext: .rgb(0xb8c0e0),
                muted: .rgb(0xa5adcb),
                accent: .rgb(0xf5a97f),
                green: .rgb(0xa6da95),
                isLight: false
            )
        case .mocha:
            ThemePalette(
                base: .rgb(0x1e1e2e),
                mantle: .rgb(0x181825),
                surface0: .rgb(0x313244),
                surface1: .rgb(0x45475a),
                border: .rgb(0x6c7086),
                text: .rgb(0xcdd6f4),
                subtext: .rgb(0xbac2de),
                muted: .rgb(0xa6adc8),
                accent: .rgb(0xcba6f7),
                green: .rgb(0xa6e3a1),
                isLight: false
            )
        }
    }

    var colors: (base: NSColor, glass: NSColor?, text: NSColor, secondary: NSColor, accent: NSColor) {
        let p = palette
        return (p.base, self == .system ? nil : p.surface0, p.text, p.subtext, p.accent)
    }

    /// The highlight behind the selected row. Increase Contrast keeps the same fill, so text stays readable,
    /// and marks the row with a strong border instead.
    func drawSelection(in rect: NSRect, radius: CGFloat, appearance: NSAppearance, pressed: Bool = false) {
        let palette = palette
        let isLight = resolvedIsLight(for: appearance)
        let contrast = DisplayOptions.increaseContrast()
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        palette.accent.withAlphaComponent(Self.selectionAlpha(isLight: isLight) + (pressed ? 0.08 : 0)).setFill()
        path.fill()

        if !isLight, !contrast {
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            let sheen = NSGradient(starting: NSColor.white.withAlphaComponent(Self.selectionSheen),
                                   ending: NSColor.white.withAlphaComponent(0))
            sheen?.draw(in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)
            NSGraphicsContext.restoreGraphicsState()
        }

        let border = contrast
            ? NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5) : path
        border.lineWidth = contrast ? 2 : 1
        (contrast ? palette.accentText : palette.accent.withAlphaComponent(isLight ? 0.36 : 0.42)).setStroke()
        border.stroke()
    }

    func resolvedIsLight(for appearance: NSAppearance) -> Bool {
        if self != .system { return palette.isLight }
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua
    }

    func accentColor(windowActive: Bool, appearance: NSAppearance) -> NSColor {
        let p = palette
        guard !windowActive else { return p.accent }
        let isLight = resolvedIsLight(for: appearance)
        let target = isLight ? p.surface1 : p.mantle
        return p.accent.blended(withFraction: isLight ? 0.45 : 0.52, of: target) ?? p.accent.withAlphaComponent(0.55)
    }
}

private extension NSColor {
    static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

enum LauncherLayout: String, CaseIterable {
    case expanded, compact

    var title: String { rawValue.capitalized }
    var width: CGFloat { self == .compact ? 490 : 600 }
    var cornerRadius: CGFloat { self == .compact ? 14 : 20 }
    var searchHeight: CGFloat { self == .compact ? 44 : 56 }
    var sectionHeight: CGFloat { self == .compact ? 0 : 24 }
    var rowHeight: CGFloat { self == .compact ? 34 : 48 }
    var iconSize: CGFloat { self == .compact ? 22 : 30 }
    var footerHeight: CGFloat { self == .compact ? 32 : 38 }
    var listTopPadding: CGFloat { self == .compact ? 6 : 4 }
    var listBottomPadding: CGFloat { self == .compact ? 6 : 8 }
    var horizontalInset: CGFloat { self == .compact ? 8 : 10 }

    func height(resultCount: Int) -> CGFloat {
        let rows = CGFloat(min(max(resultCount, 1), 6))
        return searchHeight + 1 + sectionHeight + listTopPadding + rowHeight * rows
            + listBottomPadding + 1 + footerHeight
    }
}

struct LauncherAppearance: Equatable {
    static let defaultOpacity: Double = 0.55
    static let minOpacity: Double = 0.25
    static let maxOpacity: Double = 1.0

    var theme: LauncherTheme
    var layout: LauncherLayout
    var opacity: Double
    var animateSelection: Bool

    init(theme: LauncherTheme, layout: LauncherLayout, opacity: Double = Self.defaultOpacity,
         animateSelection: Bool = true) {
        self.theme = theme
        self.layout = layout
        self.opacity = Self.clampOpacity(opacity)
        self.animateSelection = animateSelection
    }

    init(defaults: UserDefaults) {
        theme = defaults.string(forKey: "launcherTheme").flatMap(LauncherTheme.init(rawValue:)) ?? .system
        layout = defaults.string(forKey: "launcherLayout").flatMap(LauncherLayout.init(rawValue:)) ?? .expanded
        if defaults.object(forKey: "launcherOpacity") != nil {
            opacity = Self.clampOpacity(defaults.double(forKey: "launcherOpacity"))
        } else {
            opacity = Self.defaultOpacity
        }
        if defaults.object(forKey: "launcherAnimateSelection") != nil {
            animateSelection = defaults.bool(forKey: "launcherAnimateSelection")
        } else {
            animateSelection = true
        }
    }

    static func clampOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return defaultOpacity }
        return min(maxOpacity, max(minOpacity, value))
    }

    /// Slightly higher contrast surface alpha for Settings so form controls stay crisp at low opacity.
    var settingsOpacity: Double {
        min(1.0, max(0.58, opacity * 0.56 + 0.44))
    }

    func save(to defaults: UserDefaults) {
        defaults.set(theme.rawValue, forKey: "launcherTheme")
        defaults.set(layout.rawValue, forKey: "launcherLayout")
        defaults.set(opacity, forKey: "launcherOpacity")
        defaults.set(animateSelection, forKey: "launcherAnimateSelection")
    }
}

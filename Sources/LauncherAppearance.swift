import AppKit

struct ThemePalette {
    let base: NSColor
    let mantle: NSColor
    let surface0: NSColor
    let surface1: NSColor
    let border: NSColor
    let text: NSColor
    let subtext: NSColor
    let muted: NSColor
    let accent: NSColor
    let green: NSColor
    let isLight: Bool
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

    // Official Catppuccin palette tokens from https://catppuccin.com/palette/
    var palette: ThemePalette {
        switch self {
        case .system:
            ThemePalette(
                base: .windowBackgroundColor,
                mantle: .controlBackgroundColor,
                surface0: .quaternaryLabelColor.withAlphaComponent(0.18),
                surface1: .quaternaryLabelColor.withAlphaComponent(0.28),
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

    /// Text colour that is safe to store. Adding alpha to a system colour freezes it in the current light or dark mode.
    func mutedText(alpha: CGFloat) -> NSColor {
        self == .system ? palette.muted : palette.muted.withAlphaComponent(alpha)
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

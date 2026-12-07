import AppKit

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

    // Base, surface 0, text, subtext 1, and mauve from https://catppuccin.com/palette/
    var colors: (base: NSColor, glass: NSColor?, text: NSColor, secondary: NSColor, accent: NSColor) {
        switch self {
        case .system: (.windowBackgroundColor, nil, .labelColor, .secondaryLabelColor, .controlAccentColor)
        case .latte: (.rgb(0xeff1f5), .rgb(0xccd0da), .rgb(0x4c4f69), .rgb(0x5c5f77), .rgb(0x8839ef))
        case .frappe: (.rgb(0x303446), .rgb(0x414559), .rgb(0xc6d0f5), .rgb(0xb5bfe2), .rgb(0xca9ee6))
        case .macchiato: (.rgb(0x24273a), .rgb(0x363a4f), .rgb(0xcad3f5), .rgb(0xb8c0e0), .rgb(0xc6a0f6))
        case .mocha: (.rgb(0x1e1e2e), .rgb(0x313244), .rgb(0xcdd6f4), .rgb(0xbac2de), .rgb(0xcba6f7))
        }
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
    var width: CGFloat { self == .compact ? 490 : 590 }
    var rowHeight: CGFloat { self == .compact ? 32 : 46 }
    var searchHeight: CGFloat { self == .compact ? 34 : 52 }
    var iconSize: CGFloat { self == .compact ? 23 : 30 }
    var footerHeight: CGFloat { self == .compact ? 22 : 28 }
    var footerGap: CGFloat { self == .compact ? 4 : 10 }
    var topInset: CGFloat { self == .compact ? 10 : 16 }
    var bottomInset: CGFloat { self == .compact ? 9 : 14 }

    func height(resultCount: Int) -> CGFloat {
        topInset + 10 + searchHeight + rowHeight * CGFloat(min(max(resultCount, 1), 6))
            + footerGap + footerHeight + bottomInset
    }
}

struct LauncherAppearance: Equatable {
    var theme: LauncherTheme
    var layout: LauncherLayout

    init(theme: LauncherTheme, layout: LauncherLayout) {
        self.theme = theme
        self.layout = layout
    }

    init(defaults: UserDefaults) {
        theme = defaults.string(forKey: "launcherTheme").flatMap(LauncherTheme.init(rawValue:)) ?? .system
        layout = defaults.string(forKey: "launcherLayout").flatMap(LauncherLayout.init(rawValue:)) ?? .expanded
    }

    func save(to defaults: UserDefaults) {
        defaults.set(theme.rawValue, forKey: "launcherTheme")
        defaults.set(layout.rawValue, forKey: "launcherLayout")
    }
}

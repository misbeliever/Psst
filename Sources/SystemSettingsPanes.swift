import AppKit
import IOKit

struct SystemSettingPane: Equatable {
    let name: String
    let section: String
    let extensionID: String
    let symbolName: String
    let tintHex: UInt32
    let aliases: [String]

    var url: URL {
        URL(string: "x-apple.systempreferences:\(extensionID)")!
    }

    func iconImage() -> NSImage {
        let base = NSColor(
            srgbRed: CGFloat((tintHex >> 16) & 255) / 255,
            green: CGFloat((tintHex >> 8) & 255) / 255,
            blue: CGFloat(tintHex & 255) / 255,
            alpha: 1
        )
        let top = base.blended(withFraction: 0.22, of: .white) ?? base
        let bottom = base.blended(withFraction: 0.16, of: .black) ?? base

        return NSImage(size: NSSize(width: 30, height: 30), flipped: false) { rect in
            let tile = rect.insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(roundedRect: tile, xRadius: 7.5, yRadius: 7.5)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            NSGradient(starting: top, ending: bottom)?.draw(in: tile, angle: -90)
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.withAlphaComponent(0.18).setStroke()
            path.lineWidth = 0.75
            path.stroke()

            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
                .applying(.init(paletteColors: [.white]))
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let origin = NSPoint(x: rect.midX - symbol.size.width / 2, y: rect.midY - symbol.size.height / 2)
                symbol.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
    }

    private static let hasInternalBattery: Bool = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return false }
        IOObjectRelease(service)
        return true
    }()

    static let available: [SystemSettingPane] = all.filter { $0.name != "Battery" || hasInternalBattery }

    // Verified against /System/Library/ExtensionKit/Extensions on macOS 27
    static let all: [SystemSettingPane] = [
        SystemSettingPane(
            name: "Software Update", section: "System Settings · General",
            extensionID: "com.apple.Software-Update-Settings.extension",
            symbolName: "arrow.triangle.2.circlepath", tintHex: 0x636366,
            aliases: ["System Update", "macOS Update", "OS Update", "Updates"]
        ),
        SystemSettingPane(
            name: "Displays", section: "System Settings",
            extensionID: "com.apple.Displays-Settings.extension",
            symbolName: "sun.max.fill", tintHex: 0x0A84FF,
            aliases: ["Monitor", "Resolution", "Brightness", "Night Shift", "True Tone", "Screen"]
        ),
        SystemSettingPane(
            name: "Wi-Fi", section: "System Settings",
            extensionID: "com.apple.wifi-settings-extension",
            symbolName: "wifi", tintHex: 0x0A84FF,
            aliases: ["Wifi", "Wireless", "Internet"]
        ),
        SystemSettingPane(
            name: "Bluetooth", section: "System Settings",
            extensionID: "com.apple.BluetoothSettings",
            symbolName: "wave.3.right", tintHex: 0x0A84FF,
            aliases: ["AirPods", "Headphones", "Wireless Devices"]
        ),
        SystemSettingPane(
            name: "Network", section: "System Settings",
            extensionID: "com.apple.Network-Settings.extension",
            symbolName: "globe", tintHex: 0x0A84FF,
            aliases: ["Ethernet", "DNS", "Proxy", "IP Address", "Firewall"]
        ),
        SystemSettingPane(
            name: "VPN", section: "System Settings",
            extensionID: "com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension",
            symbolName: "network.badge.shield.half.filled", tintHex: 0x0A84FF,
            aliases: ["Tunnel", "WireGuard"]
        ),
        SystemSettingPane(
            name: "Sound", section: "System Settings",
            extensionID: "com.apple.Sound-Settings.extension",
            symbolName: "speaker.wave.2.fill", tintHex: 0xFF375F,
            aliases: ["Audio", "Volume", "Microphone", "Speakers", "Output", "Input"]
        ),
        SystemSettingPane(
            name: "Notifications", section: "System Settings",
            extensionID: "com.apple.Notifications-Settings.extension",
            symbolName: "bell.badge.fill", tintHex: 0xFF453A,
            aliases: ["Alerts", "Banners", "Badges"]
        ),
        SystemSettingPane(
            name: "Focus", section: "System Settings",
            extensionID: "com.apple.Focus-Settings.extension",
            symbolName: "moon.fill", tintHex: 0x5E5CE6,
            aliases: ["Do Not Disturb", "DND"]
        ),
        SystemSettingPane(
            name: "General", section: "System Settings",
            extensionID: "com.apple.systempreferences.GeneralSettings",
            symbolName: "gearshape.fill", tintHex: 0x636366,
            aliases: []
        ),
        SystemSettingPane(
            name: "About", section: "System Settings · General",
            extensionID: "com.apple.SystemProfiler.AboutExtension",
            symbolName: "laptopcomputer", tintHex: 0x636366,
            aliases: ["About This Mac", "Specs", "Serial Number", "macOS Version"]
        ),
        SystemSettingPane(
            name: "Storage", section: "System Settings · General",
            extensionID: "com.apple.settings.Storage",
            symbolName: "internaldrive.fill", tintHex: 0x636366,
            aliases: ["Disk Space", "Hard Drive", "SSD"]
        ),
        SystemSettingPane(
            name: "Login Items & Extensions", section: "System Settings · General",
            extensionID: "com.apple.LoginItems-Settings.extension",
            symbolName: "person.badge.key.fill", tintHex: 0x636366,
            aliases: ["Startup Apps", "Launch at Login", "Background Items"]
        ),
        SystemSettingPane(
            name: "AirDrop & Handoff", section: "System Settings · General",
            extensionID: "com.apple.AirDrop-Handoff-Settings.extension",
            symbolName: "airplayvideo", tintHex: 0x0A84FF,
            aliases: ["Continuity", "Universal Clipboard"]
        ),
        SystemSettingPane(
            name: "Sharing", section: "System Settings · General",
            extensionID: "com.apple.Sharing-Settings.extension",
            symbolName: "folder.badge.person.crop", tintHex: 0x0A84FF,
            aliases: ["Remote Login", "SSH", "Screen Sharing", "File Sharing"]
        ),
        SystemSettingPane(
            name: "Date & Time", section: "System Settings · General",
            extensionID: "com.apple.Date-Time-Settings.extension",
            symbolName: "clock.fill", tintHex: 0x0A84FF,
            aliases: ["Time Zone", "24-Hour"]
        ),
        SystemSettingPane(
            name: "Language & Region", section: "System Settings · General",
            extensionID: "com.apple.Localization-Settings.extension",
            symbolName: "character.bubble.fill", tintHex: 0x0A84FF,
            aliases: ["Locale", "Currency", "Temperature"]
        ),
        SystemSettingPane(
            name: "Time Machine", section: "System Settings · General",
            extensionID: "com.apple.Time-Machine-Settings.extension",
            symbolName: "clock.arrow.circlepath", tintHex: 0x30D158,
            aliases: ["Backup", "Restore"]
        ),
        SystemSettingPane(
            name: "Appearance", section: "System Settings",
            extensionID: "com.apple.Appearance-Settings.extension",
            symbolName: "circle.lefthalf.filled", tintHex: 0x5E5CE6,
            aliases: ["Dark Mode", "Light Mode", "Accent Color", "Highlight Color"]
        ),
        SystemSettingPane(
            name: "Accessibility", section: "System Settings",
            extensionID: "com.apple.Accessibility-Settings.extension",
            symbolName: "accessibility", tintHex: 0x0A84FF,
            aliases: ["Reduce Motion", "Reduce Transparency", "VoiceOver", "Zoom", "Contrast"]
        ),
        SystemSettingPane(
            name: "Control Center", section: "System Settings",
            extensionID: "com.apple.ControlCenter-Settings.extension",
            symbolName: "switch.2", tintHex: 0x636366,
            aliases: ["Menu Bar", "Clock Options"]
        ),
        SystemSettingPane(
            name: "Desktop & Dock", section: "System Settings",
            extensionID: "com.apple.Desktop-Settings.extension",
            symbolName: "dock.rectangle", tintHex: 0x3A3A3C,
            aliases: ["Hot Corners", "Stage Manager", "Mission Control", "Dock Size"]
        ),
        SystemSettingPane(
            name: "Wallpaper", section: "System Settings",
            extensionID: "com.apple.Wallpaper-Settings.extension",
            symbolName: "photo.fill", tintHex: 0x32ADE6,
            aliases: ["Desktop Background", "Screen Saver"]
        ),
        SystemSettingPane(
            name: "Battery", section: "System Settings",
            extensionID: "com.apple.Battery-Settings.extension",
            symbolName: "battery.100percent", tintHex: 0x30D158,
            aliases: ["Power", "Energy", "Low Power Mode", "Battery Health"]
        ),
        SystemSettingPane(
            name: "Lock Screen", section: "System Settings",
            extensionID: "com.apple.Lock-Screen-Settings.extension",
            symbolName: "lock.fill", tintHex: 0x3A3A3C,
            aliases: ["Sleep", "Screen Timeout", "Require Password"]
        ),
        SystemSettingPane(
            name: "Privacy & Security", section: "System Settings",
            extensionID: "com.apple.settings.PrivacySecurity.extension",
            symbolName: "hand.raised.fill", tintHex: 0x0A84FF,
            aliases: ["Permissions", "Screen Recording", "FileVault", "Location Services", "Camera", "Microphone Access"]
        ),
        SystemSettingPane(
            name: "Touch ID & Password", section: "System Settings",
            extensionID: "com.apple.Touch-ID-Settings.extension",
            symbolName: "touchid", tintHex: 0xFF375F,
            aliases: ["Fingerprint", "Change Password", "Apple Watch Unlock"]
        ),
        SystemSettingPane(
            name: "Users & Groups", section: "System Settings",
            extensionID: "com.apple.Users-Groups-Settings.extension",
            symbolName: "person.2.fill", tintHex: 0x5E5CE6,
            aliases: ["Accounts", "Guest User", "Admin"]
        ),
        SystemSettingPane(
            name: "Apple Account", section: "System Settings",
            extensionID: "com.apple.systempreferences.AppleIDSettings",
            symbolName: "person.crop.circle.fill", tintHex: 0x0A84FF,
            aliases: ["iCloud", "Apple ID", "Subscriptions"]
        ),
        SystemSettingPane(
            name: "Keyboard", section: "System Settings",
            extensionID: "com.apple.Keyboard-Settings.extension",
            symbolName: "keyboard.fill", tintHex: 0x636366,
            aliases: ["Keyboard Shortcuts", "Input Sources", "Text Replacement", "Key Repeat", "Modifier Keys"]
        ),
        SystemSettingPane(
            name: "Trackpad", section: "System Settings",
            extensionID: "com.apple.Trackpad-Settings.extension",
            symbolName: "rectangle.and.hand.point.up.left.filled", tintHex: 0x636366,
            aliases: ["Gestures", "Tap to Click", "Natural Scrolling"]
        ),
        SystemSettingPane(
            name: "Mouse", section: "System Settings",
            extensionID: "com.apple.Mouse-Settings.extension",
            symbolName: "computermouse.fill", tintHex: 0x636366,
            aliases: ["Tracking Speed", "Pointer", "Scroll Direction"]
        ),
        SystemSettingPane(
            name: "Printers & Scanners", section: "System Settings",
            extensionID: "com.apple.Print-Scan-Settings.extension",
            symbolName: "printer.fill", tintHex: 0x636366,
            aliases: ["Print", "Scanner"]
        ),
        SystemSettingPane(
            name: "Spotlight", section: "System Settings",
            extensionID: "com.apple.Spotlight-Settings.extension",
            symbolName: "magnifyingglass", tintHex: 0x636366,
            aliases: ["Search Indexing"]
        )
    ]
}

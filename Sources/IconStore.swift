import AppKit

final class IconStore {
    private let appIcons = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "local.psst.icons", qos: .userInitiated)
    private var pendingKeys: Set<String> = []
    private var paneIcons: [String: NSImage] = [:]
    private var settingsIconCache: (theme: LauncherTheme, isLight: Bool, image: NSImage)?

    lazy var clipboardCommandIcon = NSImage(systemSymbolName: "clipboard", accessibilityDescription: nil)
    lazy var clipboardEntryIcon = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)

    init() {
        appIcons.countLimit = 128
        appIcons.totalCostLimit = 2 * 1024 * 1024
    }

    func appIcon(for app: Application, size: CGFloat, onLoaded: @escaping (URL) -> Void) -> NSImage? {
        let keyString = "\(app.url.path)#\(Int(size.rounded()))"
        let key = keyString as NSString
        if let cached = appIcons.object(forKey: key) { return cached }
        guard pendingKeys.insert(keyString).inserted else { return nil }
        let url = app.url
        let pixelSize = max(16, Int((size * 2).rounded()))
        queue.async { [weak self] in
            let raw = NSWorkspace.shared.icon(forFile: url.path)
            let scaled = Self.rasterize(raw, pointSize: size, pixelSize: pixelSize)
            let cost = pixelSize * pixelSize * 4
            DispatchQueue.main.async {
                guard let self else { return }
                self.pendingKeys.remove(keyString)
                if let scaled {
                    self.appIcons.setObject(scaled, forKey: key, cost: cost)
                    onLoaded(url)
                }
            }
        }
        return nil
    }

    private static func rasterize(_ image: NSImage, pointSize: CGFloat, pixelSize: Int) -> NSImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: pixelSize * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        var proposed = NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize)
        guard let cgImage = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else {
            return nil
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
        guard let output = context.makeImage() else { return nil }
        return NSImage(cgImage: output, size: NSSize(width: pointSize, height: pointSize))
    }

    func paneIcon(for pane: SystemSettingPane) -> NSImage {
        if let cached = paneIcons[pane.extensionID] { return cached }
        let image = pane.iconImage()
        paneIcons[pane.extensionID] = image
        return image
    }

    func settingsIcon(theme: LauncherTheme, isLight: Bool) -> NSImage {
        if let cached = settingsIconCache, cached.theme == theme, cached.isLight == isLight {
            return cached.image
        }
        let image = MidnightPeek.settingsRowIcon(theme: theme)
        settingsIconCache = (theme, isLight, image)
        return image
    }

    func invalidateAppearanceCache() {
        settingsIconCache = nil
    }
}

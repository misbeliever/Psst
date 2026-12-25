import AppKit

final class LauncherPanel: NSPanel {
    var lastDragOrigin: NSPoint?
    var handleKey: ((NSEvent) -> Bool)?
    var handleFlagsChanged: ((NSEvent) -> Void)?
    var onCloseRequest: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) {
        if let onCloseRequest { onCloseRequest() } else { orderOut(sender) }
    }
    override func performClose(_ sender: Any?) {
        if let onCloseRequest { onCloseRequest() } else { orderOut(sender) }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(NSWindow.performClose(_:)) { return true }
        return super.validateMenuItem(menuItem)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .flagsChanged { handleFlagsChanged?(event) }
        if event.type == .keyDown, handleKey?(event) == true { return }
        if event.type == .leftMouseDown, let contentView, let container = contentView.superview {
            let point = container.convert(event.locationInWindow, from: nil)
            if let hit = contentView.hitTest(point), Self.isDragSurface(hit) {
                lastDragOrigin = frame.origin
                performDrag(with: event)
                return
            }
        }
        super.sendEvent(event)
    }

    static func isDragSurface(_ hit: NSView) -> Bool {
        var view: NSView? = hit
        while let current = view {
            if let field = current as? NSTextField {
                if field.isEditable || field.isSelectable { return false }
            } else if current is NSControl || current is NSTextView || current is NSScrollView {
                return false
            }
            view = current.superview
        }
        return true
    }

    static func restoredOrigin(topLeft: NSPoint, size: NSSize, in area: NSRect) -> NSPoint {
        NSPoint(x: max(area.minX, min(topLeft.x, area.maxX - size.width)),
                y: max(area.minY, min(topLeft.y, area.maxY) - size.height))
    }
}

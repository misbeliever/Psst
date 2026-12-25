import Carbon.HIToolbox

final class GlobalHotKeyManager {
    private static let signature: OSType = 0x514C4E43 // 'QLNC'
    private static let clipboardID: UInt32 = 3

    private var eventHandler: EventHandlerRef?
    private var mainHotKey: EventHotKeyRef?
    private var mainHotKeyID: UInt32 = 0
    private var clipboardHotKey: EventHotKeyRef?

    var isMainRegistered: Bool { mainHotKey != nil }
    var isClipboardRegistered: Bool { clipboardHotKey != nil }

    var onMainPressed: ((EventTime) -> Void)?
    var onClipboardPressed: (() -> Void)?

    func install() -> Bool {
        guard eventHandler == nil else { return true }
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(context).takeUnretainedValue()
            var id = EventHotKeyID()
            let paramStatus = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &id
            )
            guard paramStatus == noErr, id.signature == GlobalHotKeyManager.signature else {
                return OSStatus(eventNotHandledErr)
            }
            switch id.id {
            case manager.mainHotKeyID:
                manager.onMainPressed?(GetEventTime(event))
            case GlobalHotKeyManager.clipboardID:
                manager.onClipboardPressed?()
            default:
                return OSStatus(eventNotHandledErr)
            }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        return status == noErr
    }

    func registerMain(_ candidate: LauncherShortcut) -> Bool {
        guard eventHandler != nil else { return false }
        let nextID: UInt32 = mainHotKeyID == 1 ? 2 : 1
        var replacement: EventHotKeyRef?
        let status = RegisterEventHotKey(
            candidate.keyCode,
            candidate.modifiers,
            EventHotKeyID(signature: Self.signature, id: nextID),
            GetApplicationEventTarget(),
            0,
            &replacement
        )
        guard status == noErr, let replacement else { return false }
        if let mainHotKey { UnregisterEventHotKey(mainHotKey) }
        mainHotKey = replacement
        mainHotKeyID = nextID
        return true
    }

    func registerClipboard(_ shortcut: LauncherShortcut) -> Bool {
        if clipboardHotKey != nil { return true }
        guard eventHandler != nil else { return false }
        var replacement: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            EventHotKeyID(signature: Self.signature, id: Self.clipboardID),
            GetApplicationEventTarget(),
            0,
            &replacement
        )
        guard status == noErr, let replacement else { return false }
        clipboardHotKey = replacement
        return true
    }

    func unregisterClipboard() {
        if let clipboardHotKey { UnregisterEventHotKey(clipboardHotKey) }
        clipboardHotKey = nil
    }

    func unregisterAll() {
        if let mainHotKey { UnregisterEventHotKey(mainHotKey) }
        mainHotKey = nil
        mainHotKeyID = 0
        unregisterClipboard()
        if let eventHandler { RemoveEventHandler(eventHandler) }
        eventHandler = nil
    }

    deinit {
        unregisterAll()
    }
}

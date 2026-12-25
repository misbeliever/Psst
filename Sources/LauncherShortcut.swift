import AppKit
import Carbon.HIToolbox

struct LauncherShortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let key: String

    static let standard = LauncherShortcut(keyCode: UInt32(kVK_Space),
                                           modifiers: UInt32(controlKey | optionKey), key: "Space")
    static let clipboard = LauncherShortcut(keyCode: UInt32(kVK_ANSI_V),
                                            modifiers: UInt32(controlKey | optionKey), key: "V")

    var displayName: String {
        keyParts.joined()
    }

    var keyParts: [String] {
        let mods = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }
            .map(\.1)
        return mods + [key]
    }

    private static let reservedCommandKeyCodes: Set<Int> = [
        kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_C, kVK_ANSI_V,
        kVK_ANSI_X, kVK_ANSI_Z, kVK_ANSI_A, kVK_ANSI_Comma, kVK_Tab
    ]

    var isValid: Bool {
        modifiers & UInt32(controlKey | optionKey | cmdKey) != 0 && !key.isEmpty
    }

    var isReservedSystemCommand: Bool {
        modifiers == UInt32(cmdKey) && Self.reservedCommandKeyCodes.contains(Int(keyCode))
    }

    func conflicts(with other: LauncherShortcut) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.intersection([.control, .option, .command]).isEmpty else { return nil }
        let modifiers = [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey),
                         (.shift, shiftKey), (.command, cmdKey)]
            .reduce(0) { $1.0.intersection(flags).isEmpty ? $0 : $0 | $1.1 }
        let specialKeys = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
                           kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                           kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9,
                            kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17,
                            kVK_F18, kVK_F19, kVK_F20]
        let code = Int(event.keyCode)
        let function = functionKeys.firstIndex(of: code).map { "F\($0 + 1)" }
        let characters = event.characters(byApplyingModifiers: []) ?? ""
        let key = specialKeys[code] ?? function ?? characters.uppercased()
        guard !key.isEmpty, !key.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .privateUse
        }) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), key: key)
    }
}

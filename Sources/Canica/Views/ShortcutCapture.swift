import AppKit
import CanicaCore

/// Turns a key press into a shortcut Canica can store, or says why it cannot.
enum ShortcutCapture {
    enum Outcome: Equatable {
        case accepted(KeyCombo)
        /// Escape without modifiers closes the recorder.
        case cancelled
        /// Without Command, Option or Control the key would also type text.
        case needsModifier
        case unsupportedKey
    }

    private static let escape: UInt16 = 53

    private static let functionKeys: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]

    /// Keys whose name does not depend on the keyboard layout.
    private static let namedKeys: [UInt16: String] = [
        49: "Space", 36: "Return", 76: "Enter", 48: "Tab", 51: "Delete", 117: "Forward Delete",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "Home", 119: "End", 116: "Page Up",
        121: "Page Down", 53: "Esc",
    ]

    /// `characters` are the ones the key types on the current layout, without modifiers.
    static func outcome(keyCode: UInt16, modifiers flags: NSEvent.ModifierFlags, characters: String?) -> Outcome {
        var modifiers: KeyCombo.Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }

        if keyCode == escape, modifiers.isDisjoint(with: [.command, .option, .control]) { return .cancelled }

        let label: String
        let isFunctionKey = functionKeys[keyCode] != nil
        if let name = functionKeys[keyCode] ?? namedKeys[keyCode] {
            label = name
        } else if let first = characters?.first, first.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) {
            label = String(first).uppercased()
        } else {
            return .unsupportedKey
        }

        guard isFunctionKey || !modifiers.isDisjoint(with: [.command, .option, .control]) else {
            return .needsModifier
        }
        return .accepted(KeyCombo(keyCode: keyCode, modifiers: modifiers, keyLabel: label))
    }
}

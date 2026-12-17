import AppKit
import Testing
import CanicaCore
@testable import Canica

@Suite struct ShortcutCaptureTests {
    private func outcome(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ characters: String? = nil)
        -> ShortcutCapture.Outcome {
        ShortcutCapture.outcome(keyCode: code, modifiers: flags, characters: characters)
    }

    private func combo(_ code: UInt16, _ modifiers: KeyCombo.Modifiers, _ label: String) -> ShortcutCapture.Outcome {
        .accepted(KeyCombo(keyCode: code, modifiers: modifiers, keyLabel: label))
    }

    @Test func aLetterWithCommandIsAccepted() {
        #expect(outcome(0, .command, "a") == combo(0, .command, "A"))
    }

    @Test func everyModifierIsMapped() {
        let all: NSEvent.ModifierFlags = [.command, .shift, .option, .control]
        #expect(outcome(0, all, "a") == combo(0, [.command, .shift, .option, .control], "A"))
    }

    @Test func flagsOtherThanModifiersAreIgnored() {
        // Arrow keys carry the function and numeric pad flags.
        #expect(outcome(123, [.control, .function, .numericPad]) == combo(123, .control, "←"))
    }

    @Test func aPrintableKeyWithoutModifiersNeedsOne() {
        #expect(outcome(0, [], "a") == .needsModifier)
        #expect(outcome(49) == .needsModifier)
    }

    @Test func shiftAloneIsNotEnoughForAPrintableKey() {
        #expect(outcome(0, .shift, "a") == .needsModifier)
        #expect(outcome(18, .shift, "!") == .needsModifier)
        #expect(outcome(123, .shift) == .needsModifier)
    }

    @Test func aFunctionKeyWorksAloneAndWithShift() {
        #expect(outcome(122) == combo(122, [], "F1"))
        #expect(outcome(111, .shift) == combo(111, .shift, "F12"))
    }

    @Test func functionKeysFromF1ToF20AreNamed() {
        let codes: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        for (index, code) in codes.enumerated() {
            #expect(outcome(code) == combo(code, [], "F\(index + 1)"))
        }
    }

    @Test func specialKeysAreNamed() {
        let named: [(UInt16, String)] = [
            (49, "Space"), (36, "Return"), (48, "Tab"), (51, "Delete"), (117, "Forward Delete"),
            (123, "←"), (124, "→"), (125, "↓"), (126, "↑"), (115, "Home"), (119, "End"),
            (116, "Page Up"), (121, "Page Down"), (76, "Enter"),
        ]
        for (code, name) in named {
            #expect(outcome(code, .command, " ") == combo(code, .command, name))
        }
    }

    @Test func escapeWithoutModifiersCancels() {
        #expect(outcome(53, [], "\u{1B}") == .cancelled)
        #expect(outcome(53, .shift, "\u{1B}") == .cancelled)
    }

    @Test func escapeWithAModifierIsAShortcut() {
        #expect(outcome(53, .command, "\u{1B}") == combo(53, .command, "Esc"))
    }

    @Test func theLabelFollowsTheCharactersOfTheKeyboardLayout() {
        // Key code 41 is ";" on a US keyboard and "Ñ" on a Latin American one.
        #expect(outcome(41, .command, "ñ") == combo(41, .command, "Ñ"))
        #expect(outcome(41, .command, ";") == combo(41, .command, ";"))
        #expect(outcome(44, .option, "-") == combo(44, .option, "-"))
    }

    @Test func aKeyWithoutAUsableCharacterIsRejected() {
        #expect(outcome(10, .command, nil) == .unsupportedKey)
        #expect(outcome(10, .command, "") == .unsupportedKey)
        #expect(outcome(10, .command, "\u{7}") == .unsupportedKey)
    }

    @Test func onlyTheFirstCharacterNamesTheKey() {
        #expect(outcome(0, .command, "ab") == combo(0, .command, "A"))
    }
}

extension ShortcutCaptureTests {
    /// Closing a tab or quitting with a mouse button is a common wish: the recorder accepts
    /// shortcuts that other apps or the system may also use.
    @Test func shortcutsOfTheSystemAndOtherAppsAreAccepted() {
        #expect(ShortcutCapture.outcome(keyCode: 13, modifiers: .command, characters: "w")
            == .accepted(KeyCombo(keyCode: 13, modifiers: .command, keyLabel: "W")))
        #expect(ShortcutCapture.outcome(keyCode: 12, modifiers: .command, characters: "q")
            == .accepted(KeyCombo(keyCode: 12, modifiers: .command, keyLabel: "Q")))
        #expect(ShortcutCapture.outcome(keyCode: 48, modifiers: .command, characters: "\t")
            == .accepted(KeyCombo(keyCode: 48, modifiers: .command, keyLabel: "Tab")))
    }
}

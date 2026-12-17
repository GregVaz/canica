import CoreGraphics
import Testing
import CanicaCore
@testable import Canica

@Suite struct ActionRunnerTests {
    private static let missionControl = "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"
    private static let arrow: CGEventFlags = [.maskSecondaryFn, .maskNumericPad]

    @Test func passThroughDoesNothing() {
        #expect(ActionRunner.command(for: .passThrough) == nil)
    }

    @Test func missionControlActionsRunTheHelperWithTheirArgument() {
        #expect(ActionRunner.command(for: .missionControl) == .process(path: Self.missionControl, arguments: []))
        #expect(ActionRunner.command(for: .appExpose) == .process(path: Self.missionControl, arguments: ["2"]))
        #expect(ActionRunner.command(for: .showDesktop) == .process(path: Self.missionControl, arguments: ["1"]))
    }

    @Test func desktopsUseControlWithTheArrowKeys() {
        #expect(ActionRunner.command(for: .previousDesktop)
            == .key(code: 123, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad]))
        #expect(ActionRunner.command(for: .nextDesktop)
            == .key(code: 124, flags: [.maskControl, .maskSecondaryFn, .maskNumericPad]))
    }

    @Test func browserNavigationUsesCommandWithTheArrowKeys() {
        #expect(ActionRunner.command(for: .browserBack)
            == .key(code: 123, flags: [.maskCommand, .maskSecondaryFn, .maskNumericPad]))
        #expect(ActionRunner.command(for: .browserForward)
            == .key(code: 124, flags: [.maskCommand, .maskSecondaryFn, .maskNumericPad]))
    }

    @Test func mediaActionsUseTheHIDSystemKeyCodes() {
        #expect(ActionRunner.command(for: .volumeUp) == .media(key: 0))
        #expect(ActionRunner.command(for: .volumeDown) == .media(key: 1))
        #expect(ActionRunner.command(for: .mute) == .media(key: 7))
        #expect(ActionRunner.command(for: .playPause) == .media(key: 16))
        #expect(ActionRunner.command(for: .nextTrack) == .media(key: 17))
        #expect(ActionRunner.command(for: .previousTrack) == .media(key: 18))
    }

    @Test func shortcutsCarryExactlyTheirModifiers() {
        let combo = KeyCombo(keyCode: 40, modifiers: [.command, .shift, .option, .control], keyLabel: "K")
        #expect(ActionRunner.command(for: .shortcut(combo))
            == .key(code: 40, flags: [.maskCommand, .maskShift, .maskAlternate, .maskControl]))
        let plain = KeyCombo(keyCode: 40, modifiers: [], keyLabel: "K")
        #expect(ActionRunner.command(for: .shortcut(plain)) == .key(code: 40, flags: []))
    }

    @Test func arrowShortcutsGetTheFlagsOfRealArrowKeys() {
        for code: UInt16 in 123...126 {
            let combo = KeyCombo(keyCode: code, modifiers: [.option], keyLabel: "arrow")
            #expect(ActionRunner.command(for: .shortcut(combo))
                == .key(code: CGKeyCode(code), flags: [.maskAlternate, .maskSecondaryFn, .maskNumericPad]))
        }
    }

    @Test func mediaKeyEventDataMatchesWhatTheKeyboardSends() {
        // key << 16 | state << 8, with state 0xA for down and 0xB for up.
        #expect(ActionRunner.mediaData1(key: 16, isDown: true) == (16 << 16) | (0xA << 8))
        #expect(ActionRunner.mediaData1(key: 16, isDown: false) == (16 << 16) | (0xB << 8))
        #expect(ActionRunner.mediaModifierFlags(isDown: true) == 0xA00)
        #expect(ActionRunner.mediaModifierFlags(isDown: false) == 0xB00)
    }
}

import Foundation
import Testing
@testable import CanicaCore

@Suite struct ActionTests {
    private func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private let controlK = KeyCombo(keyCode: 40, modifiers: [.control], keyLabel: "K")

    @Test func displayListsModifiersInControlOptionShiftCommandOrder() {
        let combo = KeyCombo(keyCode: 40, modifiers: [.command, .shift, .option, .control], keyLabel: "K")
        #expect(combo.display == "⌃⌥⇧⌘K")
    }

    @Test func displayOmitsModifiersThatAreNotSet() {
        #expect(KeyCombo(keyCode: 96, modifiers: [], keyLabel: "F5").display == "F5")
        #expect(KeyCombo(keyCode: 123, modifiers: [.command], keyLabel: "←").display == "⌘←")
    }

    @Test func onlyTheVolumeActionsRepeatWhileTilted() {
        let repeating: Set<Action> = [.volumeUp, .volumeDown]
        let others: [Action] = [
            .passThrough, .missionControl, .appExpose, .showDesktop, .previousDesktop,
            .nextDesktop, .browserBack, .browserForward, .mute, .playPause, .nextTrack,
            .previousTrack, .shortcut(controlK),
        ]
        #expect(repeating.allSatisfy { $0.repeatsWhileTilted })
        #expect(others.allSatisfy { !$0.repeatsWhileTilted })
    }

    @Test func simpleActionsEncodeAsAPlainString() throws {
        #expect(try encode(Action.missionControl) == "\"missionControl\"")
        #expect(try encode(Action.passThrough) == "\"passThrough\"")
    }

    @Test func aShortcutEncodesAsAReadableObject() throws {
        let json = try encode(Action.shortcut(controlK))
        #expect(json == #"{"shortcut":{"keyCode":40,"keyLabel":"K","modifiers":["control"]}}"#)
    }

    @Test func everyActionSurvivesARoundTrip() throws {
        let actions: [Action] = [
            .passThrough, .missionControl, .appExpose, .showDesktop, .previousDesktop,
            .nextDesktop, .browserBack, .browserForward, .volumeUp, .volumeDown, .mute,
            .playPause, .nextTrack, .previousTrack,
            .shortcut(KeyCombo(keyCode: 40, modifiers: [.command, .option], keyLabel: "K")),
        ]
        for action in actions {
            #expect(try decode(Action.self, try encode(action)) == action)
        }
    }

    @Test func everySimpleActionEncodesToItsOwnCaseName() throws {
        // The exhaustive switch stops compiling when a case is added, so the table cannot be forgotten.
        func name(_ action: Action) -> String? {
            switch action {
            case .passThrough: "passThrough"
            case .missionControl: "missionControl"
            case .appExpose: "appExpose"
            case .showDesktop: "showDesktop"
            case .previousDesktop: "previousDesktop"
            case .nextDesktop: "nextDesktop"
            case .browserBack: "browserBack"
            case .browserForward: "browserForward"
            case .volumeUp: "volumeUp"
            case .volumeDown: "volumeDown"
            case .mute: "mute"
            case .playPause: "playPause"
            case .nextTrack: "nextTrack"
            case .previousTrack: "previousTrack"
            case .shortcut: nil
            }
        }
        let all: [Action] = [
            .passThrough, .missionControl, .appExpose, .showDesktop, .previousDesktop, .nextDesktop,
            .browserBack, .browserForward, .volumeUp, .volumeDown, .mute, .playPause, .nextTrack, .previousTrack,
        ]
        for action in all {
            let expected = try #require(name(action))
            #expect(try encode(action) == "\"\(expected)\"")
            #expect(try decode(Action.self, "\"\(expected)\"") == action)
        }
    }

    @Test func anUnknownActionNameFailsToDecode() {
        #expect(throws: (any Error).self) { try decode(Action.self, "\"teleport\"") }
    }

    @Test func modifiersEncodeAsNamesInAFixedOrder() throws {
        let all: KeyCombo.Modifiers = [.command, .shift, .option, .control]
        #expect(try encode(all) == #"["control","option","shift","command"]"#)
        #expect(try encode(KeyCombo.Modifiers()) == "[]")
    }

    @Test func anUnknownModifierNameFailsToDecode() {
        #expect(throws: (any Error).self) { try decode(KeyCombo.Modifiers.self, #"["hyper"]"#) }
    }
}

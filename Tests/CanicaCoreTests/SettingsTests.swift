import Foundation
import Testing
@testable import CanicaCore

@Suite struct SettingsTests {
    private func decode(_ json: String) throws -> Settings {
        try JSONDecoder().decode(Settings.self, from: Data(json.utf8))
    }

    @Test func defaultsAreVersionOneUnpausedWithNoAssignedActions() {
        #expect(Settings.defaults.version == 1)
        #expect(!Settings.defaults.isPaused)
        #expect(Settings.defaults.actions.isEmpty)
    }

    @Test func aMissingActionIsPassThrough() {
        #expect(Settings.defaults.action(for: .back, on: .mxErgo) == .passThrough)
    }

    @Test func setActionStoresTheActionForThatMouseAndControl() {
        var settings = Settings.defaults
        settings.setAction(.mute, for: .back, on: .mxErgo)
        #expect(settings.action(for: .back, on: .mxErgo) == .mute)
        #expect(settings.action(for: .forward, on: .mxErgo) == .passThrough)
        #expect(settings.actions["mx-ergo"] == [.back: .mute])
    }

    @Test func settingsSurviveARoundTrip() throws {
        var settings = Settings.defaults
        settings.isPaused = true
        settings.setAction(.missionControl, for: .tiltLeft, on: .mxErgo)
        settings.setAction(.shortcut(KeyCombo(keyCode: 40, modifiers: [.command], keyLabel: "K")),
                           for: .wheelClick, on: .mxErgo)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(Settings.self, from: data) == settings)
    }

    @Test func theFileReadsAsControlNamesToActionNames() throws {
        var settings = Settings.defaults
        settings.setAction(.mute, for: .back, on: .mxErgo)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(settings), as: UTF8.self)
        #expect(json == #"{"actions":{"mx-ergo":{"back":"mute"}},"isPaused":false,"version":1}"#)
    }

    @Test func anUnknownControlDropsOnlyThatEntry() throws {
        let settings = try decode(#"""
        {"version":1,"isPaused":false,"actions":{"mx-ergo":{"back":"mute","thumbWheel":"mute","forward":"playPause"}}}
        """#)
        #expect(settings.action(for: .back, on: .mxErgo) == .mute)
        #expect(settings.action(for: .forward, on: .mxErgo) == .playPause)
        #expect(settings.actions["mx-ergo"]?.count == 2)
    }

    @Test func anUnknownActionDropsOnlyThatEntry() throws {
        let settings = try decode(#"""
        {"version":1,"isPaused":false,"actions":{"mx-ergo":{"back":"teleport","forward":"playPause"}}}
        """#)
        #expect(settings.action(for: .back, on: .mxErgo) == .passThrough)
        #expect(settings.action(for: .forward, on: .mxErgo) == .playPause)
    }

    @Test func aMalformedShortcutDropsOnlyThatEntry() throws {
        let settings = try decode(#"""
        {"version":1,"isPaused":false,"actions":{"mx-ergo":{"back":{"shortcut":{"keyCode":"x"}},"forward":"mute"}}}
        """#)
        #expect(settings.action(for: .back, on: .mxErgo) == .passThrough)
        #expect(settings.action(for: .forward, on: .mxErgo) == .mute)
    }

    @Test func entriesForUnknownMiceAreKeptSoTheyAreNotLostOnSave() throws {
        let settings = try decode(#"""
        {"version":1,"isPaused":true,"actions":{"mx-master-2s":{"back":"mute"}}}
        """#)
        #expect(settings.actions["mx-master-2s"] == [.back: .mute])
        #expect(settings.isPaused)
    }
}

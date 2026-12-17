import Foundation
import Testing
@testable import CanicaCore

/// Every test works inside its own temporary folder; the real settings file is never touched.
@Suite struct SettingsStoreTests {
    private func withTemporaryFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("canica-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func permissions(_ url: URL) throws -> Int {
        let value = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        return try #require(value).intValue
    }

    private var sample: Settings {
        var settings = Settings.defaults
        settings.setAction(.mute, for: .back, on: .mxErgo)
        return settings
    }

    @Test func aMissingFileGivesDefaultsWithoutCreatingAnything() throws {
        try withTemporaryFolder { folder in
            let url = folder.appendingPathComponent("config.json")
            #expect(SettingsStore(fileURL: url).load() == .defaults)
            #expect(!exists(folder))
        }
    }

    @Test func saveCreatesTheFolderPrivatelyAndLoadReadsItBack() throws {
        try withTemporaryFolder { folder in
            let url = folder.appendingPathComponent("config.json")
            let store = SettingsStore(fileURL: url)
            try store.save(sample)
            #expect(store.load() == sample)
            #expect(try permissions(folder) == 0o700)
        }
    }

    @Test func theSavedFileIsPrivateToTheUser() throws {
        try withTemporaryFolder { folder in
            let url = folder.appendingPathComponent("config.json")
            try SettingsStore(fileURL: url).save(sample)
            #expect(try permissions(url) == 0o600)
        }
    }

    @Test func savingAgainReplacesTheFileAndKeepsItPrivate() throws {
        try withTemporaryFolder { folder in
            let url = folder.appendingPathComponent("config.json")
            let store = SettingsStore(fileURL: url)
            try store.save(sample)
            try store.save(.defaults)
            #expect(store.load() == .defaults)
            #expect(try permissions(url) == 0o600)
        }
    }

    @Test func aDamagedFileGivesDefaultsAndIsCopiedToTheBackup() throws {
        try withTemporaryFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            let backup = folder.appendingPathComponent("config.backup.json")
            try Data("{ not json".utf8).write(to: url)
            #expect(SettingsStore(fileURL: url).load() == .defaults)
            #expect(try Data(contentsOf: backup) == Data("{ not json".utf8))
        }
    }

    @Test func aFileFromANewerVersionGivesDefaultsAndIsCopiedToTheBackup() throws {
        try withTemporaryFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            let backup = folder.appendingPathComponent("config.backup.json")
            let newer = Data(#"{"version":2,"isPaused":true,"actions":{}}"#.utf8)
            try newer.write(to: url)
            #expect(SettingsStore(fileURL: url).load() == .defaults)
            #expect(try Data(contentsOf: backup) == newer)
        }
    }

    @Test func anExistingBackupIsReplaced() throws {
        try withTemporaryFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            let backup = folder.appendingPathComponent("config.backup.json")
            try Data("old backup".utf8).write(to: backup)
            try Data("damaged".utf8).write(to: url)
            _ = SettingsStore(fileURL: url).load()
            #expect(try Data(contentsOf: backup) == Data("damaged".utf8))
        }
    }

    @Test func aValidFileDoesNotCreateABackup() throws {
        try withTemporaryFolder { folder in
            let url = folder.appendingPathComponent("config.json")
            let store = SettingsStore(fileURL: url)
            try store.save(sample)
            _ = store.load()
            #expect(!exists(folder.appendingPathComponent("config.backup.json")))
        }
    }

    @Test func aFileWithAnUnknownEntryLoadsTheRestWithoutABackup() throws {
        try withTemporaryFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            try Data(#"{"version":1,"isPaused":false,"actions":{"mx-ergo":{"back":"teleport","forward":"mute"}}}"#.utf8)
                .write(to: url)
            let loaded = SettingsStore(fileURL: url).load()
            #expect(loaded.action(for: .forward, on: .mxErgo) == .mute)
            #expect(!exists(folder.appendingPathComponent("config.backup.json")))
        }
    }

    @Test func savingOverAnExistingWorldReadableFileMakesItPrivate() throws {
        try withTemporaryFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            try Data("{}".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            try SettingsStore(fileURL: url).save(sample)
            #expect(try permissions(url) == 0o600)
        }
    }

    @Test func aFileThatCannotBeReadIsKeptAsTheBackupAndLaterSavesDoNotTouchIt() throws {
        try withTemporaryFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            let backup = folder.appendingPathComponent("config.backup.json")
            let content = Data(#"{"version":1,"isPaused":true,"actions":{}}"#.utf8)
            try content.write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)

            let store = SettingsStore(fileURL: url)
            #expect(store.load() == .defaults)
            #expect(!exists(url))
            try store.save(sample)

            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
            #expect(try Data(contentsOf: backup) == content)
        }
    }

    @Test func makingABackupLeavesNoTemporaryFileBehind() throws {
        try withTemporaryFolder { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("config.json")
            try Data("damaged".utf8).write(to: url)
            _ = SettingsStore(fileURL: url).load()
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            #expect(names == ["config.backup.json", "config.json"])
        }
    }

    @Test func savingLeavesNoTemporaryFileBehind() throws {
        try withTemporaryFolder { folder in
            let url = folder.appendingPathComponent("config.json")
            try SettingsStore(fileURL: url).save(sample)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["config.json"])
        }
    }
}

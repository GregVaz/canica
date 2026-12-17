import Foundation

public struct Settings: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var isPaused: Bool
    public var actions: [String: [Control: Action]]

    public init(version: Int = Settings.currentVersion, isPaused: Bool = false,
                actions: [String: [Control: Action]] = [:]) {
        self.version = version
        self.isPaused = isPaused
        self.actions = actions
    }

    public static let defaults = Settings()

    public func action(for control: Control, on mouse: MouseModel) -> Action {
        actions[mouse.id]?[control] ?? .passThrough
    }

    public mutating func setAction(_ action: Action, for control: Control, on mouse: MouseModel) {
        actions[mouse.id, default: [:]][control] = action
    }

    private enum CodingKeys: String, CodingKey { case version, isPaused, actions }

    /// Decodes an action that may be unknown or malformed into nil instead of failing the whole file.
    private struct Lenient: Decodable {
        let action: Action?
        init(from decoder: any Decoder) throws {
            action = try? Action(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        let raw = try container.decodeIfPresent([String: [String: Lenient]].self, forKey: .actions) ?? [:]
        // Mice that Canica does not know are kept, so saving never erases their mapping.
        actions = raw.mapValues { entries in
            var result: [Control: Action] = [:]
            for (name, lenient) in entries {
                if let control = Control(rawValue: name), let action = lenient.action {
                    result[control] = action
                }
            }
            return result
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(isPaused, forKey: .isPaused)
        let named = actions.mapValues { entries in
            Dictionary(uniqueKeysWithValues: entries.map { ($0.key.rawValue, $0.value) })
        }
        try container.encode(named, forKey: .actions)
    }
}

public struct SettingsStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private var backupURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("config.backup.json")
    }

    public func load() -> Settings {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .defaults
        } catch {
            // Unreadable is not missing: move the file aside so the next save cannot overwrite it.
            // rename(2) needs no read permission on the file itself.
            _ = rename(fileURL.path, backupURL.path)
            return .defaults
        }
        if let settings = try? JSONDecoder().decode(Settings.self, from: data),
           settings.version <= Settings.currentVersion {
            return settings
        }
        keepBackup(of: data)
        return .defaults
    }

    public func save(_ settings: Settings) throws {
        let fileManager = FileManager.default
        let folder = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try writePrivately(try encoder.encode(settings), to: fileURL)
    }

    /// Writes a 0600 temporary file next to `destination` and renames it over it. Unlike
    /// `replaceItemAt`, `rename(2)` keeps the temporary file's mode when the destination exists.
    private func writePrivately(_ data: Data, to destination: URL) throws {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".config-\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: temporary.path, contents: data,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        guard rename(temporary.path, destination.path) == 0 else {
            let code = errno
            try? FileManager.default.removeItem(at: temporary)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }

    /// The previous backup is only replaced once the new one is fully written.
    private func keepBackup(of data: Data) {
        try? writePrivately(data, to: backupURL)
    }
}

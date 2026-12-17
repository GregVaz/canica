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
        guard let data = try? Data(contentsOf: fileURL) else { return .defaults }
        if let settings = try? JSONDecoder().decode(Settings.self, from: data),
           settings.version <= Settings.currentVersion {
            return settings
        }
        keepBackup()
        return .defaults
    }

    public func save(_ settings: Settings) throws {
        let fileManager = FileManager.default
        let folder = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)

        // Create the temporary file already private, then swap it in: the file is never readable by others.
        let temporary = folder.appendingPathComponent(".config-\(UUID().uuidString).tmp")
        guard fileManager.createFile(atPath: temporary.path, contents: data,
                                     attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            _ = try fileManager.replaceItemAt(fileURL, withItemAt: temporary)
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
    }

    private func keepBackup() {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: backupURL)
        try? fileManager.copyItem(at: fileURL, to: backupURL)
    }
}

import Foundation

public struct KeyCombo: Codable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let command = Modifiers(rawValue: 1 << 0)
        public static let shift = Modifiers(rawValue: 1 << 1)
        public static let option = Modifiers(rawValue: 1 << 2)
        public static let control = Modifiers(rawValue: 1 << 3)

        /// Display order of macOS menus. Also the order of names in the file.
        private static let named: [(name: String, symbol: String, value: Modifiers)] = [
            ("control", "⌃", .control), ("option", "⌥", .option),
            ("shift", "⇧", .shift), ("command", "⌘", .command),
        ]

        var symbols: String {
            Self.named.filter { contains($0.value) }.map(\.symbol).joined()
        }

        public init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            var result: Modifiers = []
            while !container.isAtEnd {
                let name = try container.decode(String.self)
                guard let match = Self.named.first(where: { $0.name == name }) else {
                    throw DecodingError.dataCorruptedError(
                        in: container, debugDescription: "Unknown modifier \"\(name)\"")
                }
                result.insert(match.value)
            }
            self = result
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.unkeyedContainer()
            for entry in Self.named where contains(entry.value) {
                try container.encode(entry.name)
            }
        }
    }

    public var keyCode: UInt16
    public var modifiers: Modifiers
    public var keyLabel: String

    public init(keyCode: UInt16, modifiers: Modifiers, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public var display: String { modifiers.symbols + keyLabel }
}

public enum Action: Codable, Hashable, Sendable {
    case passThrough, missionControl, appExpose, showDesktop, previousDesktop, nextDesktop
    case browserBack, browserForward
    case volumeUp, volumeDown, mute, playPause, nextTrack, previousTrack
    case shortcut(KeyCombo)

    public var repeatsWhileTilted: Bool {
        self == .volumeUp || self == .volumeDown
    }

    private static let simple: [(name: String, action: Action)] = [
        ("passThrough", .passThrough), ("missionControl", .missionControl),
        ("appExpose", .appExpose), ("showDesktop", .showDesktop),
        ("previousDesktop", .previousDesktop), ("nextDesktop", .nextDesktop),
        ("browserBack", .browserBack), ("browserForward", .browserForward),
        ("volumeUp", .volumeUp), ("volumeDown", .volumeDown), ("mute", .mute),
        ("playPause", .playPause), ("nextTrack", .nextTrack), ("previousTrack", .previousTrack),
    ]

    private enum ShortcutKey: String, CodingKey { case shortcut }

    public init(from decoder: any Decoder) throws {
        if let name = try? decoder.singleValueContainer().decode(String.self) {
            guard let match = Self.simple.first(where: { $0.name == name }) else {
                throw DecodingError.dataCorrupted(.init(
                    codingPath: decoder.codingPath, debugDescription: "Unknown action \"\(name)\""))
            }
            self = match.action
            return
        }
        let container = try decoder.container(keyedBy: ShortcutKey.self)
        self = .shortcut(try container.decode(KeyCombo.self, forKey: .shortcut))
    }

    public func encode(to encoder: any Encoder) throws {
        if case .shortcut(let combo) = self {
            var container = encoder.container(keyedBy: ShortcutKey.self)
            try container.encode(combo, forKey: .shortcut)
            return
        }
        var container = encoder.singleValueContainer()
        try container.encode(Self.simple.first { $0.action == self }!.name)
    }
}

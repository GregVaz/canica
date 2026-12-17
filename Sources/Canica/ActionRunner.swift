import AppKit
import CanicaCore
import os

struct ActionRunner: Sendable {
    enum Command: Equatable {
        case process(path: String, arguments: [String])
        case key(code: CGKeyCode, flags: CGEventFlags)
        case media(key: Int)
    }

    private static let missionControl = "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"
    private static let arrowKeys: ClosedRange<CGKeyCode> = 123...126
    private static let arrowFlags: CGEventFlags = [.maskSecondaryFn, .maskNumericPad]
    private static let logger = Logger(subsystem: "dev.canica.Canica", category: "actions")

    // NX_KEYTYPE_* from IOKit's ev_keymap.h.
    private enum MediaKey {
        static let soundUp = 0, soundDown = 1, mute = 7, play = 16, next = 17, previous = 18
    }

    static func command(for action: Action) -> Command? {
        switch action {
        case .passThrough: nil
        case .missionControl: .process(path: missionControl, arguments: [])
        case .appExpose: .process(path: missionControl, arguments: ["2"])
        case .showDesktop: .process(path: missionControl, arguments: ["1"])
        case .previousDesktop: arrow(123, [.maskControl])
        case .nextDesktop: arrow(124, [.maskControl])
        case .browserBack: arrow(123, [.maskCommand])
        case .browserForward: arrow(124, [.maskCommand])
        case .volumeUp: .media(key: MediaKey.soundUp)
        case .volumeDown: .media(key: MediaKey.soundDown)
        case .mute: .media(key: MediaKey.mute)
        case .playPause: .media(key: MediaKey.play)
        case .nextTrack: .media(key: MediaKey.next)
        case .previousTrack: .media(key: MediaKey.previous)
        case .shortcut(let combo): shortcut(combo)
        }
    }

    private static func arrow(_ code: CGKeyCode, _ flags: CGEventFlags) -> Command {
        .key(code: code, flags: flags.union(arrowFlags))
    }

    private static func shortcut(_ combo: KeyCombo) -> Command {
        var flags: CGEventFlags = []
        if combo.modifiers.contains(.command) { flags.insert(.maskCommand) }
        if combo.modifiers.contains(.shift) { flags.insert(.maskShift) }
        if combo.modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if combo.modifiers.contains(.control) { flags.insert(.maskControl) }
        let code = CGKeyCode(combo.keyCode)
        return arrowKeys.contains(code) ? arrow(code, flags) : .key(code: code, flags: flags)
    }

    /// Layout of `data1` of a system-defined media key event: key code, then 0xA (down) or 0xB (up).
    static func mediaData1(key: Int, isDown: Bool) -> Int {
        (key << 16) | ((isDown ? 0xA : 0xB) << 8)
    }

    static func mediaModifierFlags(isDown: Bool) -> UInt {
        isDown ? 0xA00 : 0xB00
    }

    func run(_ action: Action) {
        guard let command = Self.command(for: action) else { return }
        switch command {
        case .process(let path, let arguments): Self.launch(path, arguments)
        case .key(let code, let flags): Self.press(code, flags)
        case .media(let key): Self.pressMedia(key)
        }
    }

    private static func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        // Keeps the Process object alive until the child exits, so it is reaped.
        process.terminationHandler = { _ in }
        do {
            try process.run()
        } catch {
            logger.error("Could not run \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func press(_ code: CGKeyCode, _ flags: CGEventFlags) {
        // A private source keeps the keys the user is holding out of the event.
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown) else {
                logger.error("Could not create a key event")
                return
            }
            event.flags = flags
            post(event)
        }
    }

    private static func pressMedia(_ key: Int) {
        for isDown in [true, false] {
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: mediaModifierFlags(isDown: isDown)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: mediaData1(key: key, isDown: isDown), data2: -1)
            guard let cgEvent = event?.cgEvent else {
                logger.error("Could not create a media key event")
                return
            }
            post(cgEvent)
        }
    }

    private static func post(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: EventTap.marker)
        event.post(tap: .cghidEventTap)
    }
}

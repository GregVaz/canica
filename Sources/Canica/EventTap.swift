import AppKit
import CanicaCore
@preconcurrency import CoreFoundation
import os

protocol EventTapping: AnyObject {
    func start() -> Bool
    func stop()
}

/// A `CGEventTap` for the extra mouse buttons and the wheel, on its own thread so that nothing
/// in the interface can delay the mouse. Call `start` and `stop` from one thread at a time.
final class EventTap: EventTapping {
    /// Written on posted events so that Canica ignores what it generates itself ("CANI").
    static let marker: Int64 = 0x4341_4E49

    static let eventMask: CGEventMask =
        (1 << CGEventType.otherMouseDown.rawValue)
        | (1 << CGEventType.otherMouseUp.rawValue)
        | (1 << CGEventType.scrollWheel.rawValue)

    private static let logger = Logger(subsystem: "dev.canica.Canica", category: "tap")

    /// Shared with the tap thread. `port` is set before the thread starts and never changes.
    private final class Context: @unchecked Sendable {
        let handler: @Sendable (InputEvent) -> Bool
        var port: CFMachPort?
        init(handler: @escaping @Sendable (InputEvent) -> Bool) { self.handler = handler }
    }

    private struct Running {
        let context: Context
        let port: CFMachPort
        let runLoop: CFRunLoop
        let finished: DispatchSemaphore
    }

    private let handler: @Sendable (InputEvent) -> Bool
    private var running: Running?

    init(handler: @escaping @Sendable (InputEvent) -> Bool) {
        self.handler = handler
    }

    deinit { stop() }

    /// False if macOS refused the tap, typically because Accessibility is not granted.
    func start() -> Bool {
        guard running == nil else { return true }
        let context = Context(handler: handler)
        let refcon = Unmanaged.passRetained(context).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: Self.eventMask, callback: Self.callback, userInfo: refcon) else {
            Unmanaged<Context>.fromOpaque(refcon).release()
            Self.logger.error("The event tap could not be created")
            return false
        }
        context.port = port

        let ready = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let box = RunLoopBox()
        let thread = Thread {
            guard let port = context.port else { return }
            let runLoop = CFRunLoopGetCurrent()!
            let source = CFMachPortCreateRunLoopSource(nil, port, 0)!
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            box.runLoop = runLoop
            // Signals from inside the loop: CFRunLoopStop does nothing before the loop is running.
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { ready.signal() }
            CFRunLoopRun()
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            finished.signal()
        }
        thread.name = "dev.canica.event-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        running = Running(context: context, port: port, runLoop: box.runLoop!, finished: finished)
        return true
    }

    func stop() {
        guard let running else { return }
        self.running = nil
        CGEvent.tapEnable(tap: running.port, enable: false)
        CFRunLoopStop(running.runLoop)
        // The thread may be inside the handler: wait until it has left the run loop.
        running.finished.wait()
        CFMachPortInvalidate(running.port)
        // Balances the retain of `start`. No callback can arrive after the thread has ended.
        Unmanaged.passUnretained(running.context).release()
    }

    private final class RunLoopBox: @unchecked Sendable {
        var runLoop: CFRunLoop?
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let context = Unmanaged<Context>.fromOpaque(refcon).takeUnretainedValue()
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let port = context.port { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        case .scrollWheel:
            // NSEvent(cgEvent:) copies the data, so it is safe off the main thread.
            let inverted = isDirectionInverted(event)
            guard let input = inputEvent(type: type, event: event, isDirectionInverted: inverted) else {
                return Unmanaged.passUnretained(event)
            }
            return context.handler(input) ? nil : Unmanaged.passUnretained(event)
        default:
            guard let input = inputEvent(type: type, event: event, isDirectionInverted: false) else {
                return Unmanaged.passUnretained(event)
            }
            return context.handler(input) ? nil : Unmanaged.passUnretained(event)
        }
    }

    static func isDirectionInverted(_ event: CGEvent) -> Bool {
        NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? false
    }

    /// nil for anything Canica must leave alone: its own events, other event types, and scrolls
    /// that are not a pure horizontal tilt (macOS turns Shift plus the wheel into horizontal scroll).
    static func inputEvent(type: CGEventType, event: CGEvent, isDirectionInverted: Bool) -> InputEvent? {
        guard event.getIntegerValueField(.eventSourceUserData) != marker else { return nil }
        switch type {
        case .otherMouseDown:
            return .buttonDown(Int(event.getIntegerValueField(.mouseEventButtonNumber)))
        case .otherMouseUp:
            return .buttonUp(Int(event.getIntegerValueField(.mouseEventButtonNumber)))
        case .scrollWheel:
            guard !event.flags.contains(.maskShift) else { return nil }
            let vertical = delta(event, fixedPoint: .scrollWheelEventFixedPtDeltaAxis1, line: .scrollWheelEventDeltaAxis1)
            guard vertical == 0 else { return nil }
            let horizontal = delta(event, fixedPoint: .scrollWheelEventFixedPtDeltaAxis2, line: .scrollWheelEventDeltaAxis2)
            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            return .scroll(horizontal: isDirectionInverted ? -horizontal : horizontal, isContinuous: isContinuous)
        default:
            return nil
        }
    }

    private static func delta(_ event: CGEvent, fixedPoint: CGEventField, line: CGEventField) -> Double {
        let value = event.getDoubleValueField(fixedPoint)
        return value != 0 ? value : Double(event.getIntegerValueField(line))
    }
}

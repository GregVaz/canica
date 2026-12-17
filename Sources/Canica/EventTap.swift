import AppKit
import ApplicationServices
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

    private static let logger = Logger(subsystem: "io.github.gregvaz.canica", category: "tap")

    /// Shared with the tap thread. `port` is set before the thread starts and never changes.
    private final class Context: @unchecked Sendable {
        let handler: @Sendable (InputEvent) -> Bool
        let onInterrupted: @Sendable () -> Void
        var port: CFMachPort?
        init(handler: @escaping @Sendable (InputEvent) -> Bool, onInterrupted: @escaping @Sendable () -> Void) {
            self.handler = handler
            self.onInterrupted = onInterrupted
        }
    }

    private struct Running {
        let context: Context
        let port: CFMachPort
        let runLoop: CFRunLoop
        let finished: DispatchSemaphore
    }

    private let handler: @Sendable (InputEvent) -> Bool
    private let onInterrupted: @Sendable () -> Void
    private var running: Running?

    /// `onInterrupted` runs on the tap thread when macOS disabled the tap: events were lost.
    init(handler: @escaping @Sendable (InputEvent) -> Bool, onInterrupted: @escaping @Sendable () -> Void) {
        self.handler = handler
        self.onInterrupted = onInterrupted
    }

    deinit { stop() }

    /// False if macOS refused the tap, typically because Accessibility is not granted.
    func start() -> Bool {
        guard running == nil else { return true }
        let context = Context(handler: handler, onInterrupted: onInterrupted)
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
        thread.name = "io.github.gregvaz.canica.event-tap"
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
            // A withdrawn permission must not be undone by enabling the tap again.
            if AXIsProcessTrusted(), let port = context.port { CGEvent.tapEnable(tap: port, enable: true) }
            context.onInterrupted()
            return Unmanaged.passUnretained(event)
        default:
            // NSEvent(cgEvent:) copies the data, so it is safe off the main thread.
            guard let input = inputEvent(type: type, event: event,
                                         isDirectionInverted: { isDirectionInverted(event) }) else {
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
    /// `isDirectionInverted` is asked only for a real tilt: building the NSEvent costs too much for
    /// the trackpad and vertical scrolling, which are most scroll events.
    static func inputEvent(type: CGEventType, event: CGEvent, isDirectionInverted: () -> Bool) -> InputEvent? {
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
            guard horizontal != 0, event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return nil }
            return .scroll(horizontal: isDirectionInverted() ? -horizontal : horizontal, isContinuous: false)
        default:
            return nil
        }
    }

    private static func delta(_ event: CGEvent, fixedPoint: CGEventField, line: CGEventField) -> Double {
        let value = event.getDoubleValueField(fixedPoint)
        return value != 0 ? value : Double(event.getIntegerValueField(line))
    }
}

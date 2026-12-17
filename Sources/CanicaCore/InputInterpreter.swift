import Foundation

public enum InputEvent: Equatable, Sendable {
    case buttonDown(Int), buttonUp(Int)
    case scroll(horizontal: Double, isContinuous: Bool)
}

public struct Decision: Equatable, Sendable {
    public var swallow: Bool
    public var run: Action?
    public var pressed: Control?
    public var released: Control?

    public init(swallow: Bool = false, run: Action? = nil, pressed: Control? = nil, released: Control? = nil) {
        self.swallow = swallow
        self.run = run
        self.pressed = pressed
        self.released = released
    }
}

public struct InputInterpreter: Sendable {
    /// A tilt that goes quiet for this long ends, and the next event starts a new one.
    static let tiltGap: TimeInterval = 0.3
    static let repeatInterval: TimeInterval = 0.08

    private struct Press {
        var swallowed: Bool
        var litUp: Bool
    }

    private var presses: [Control: Press] = [:]
    private var lastTiltEvent: [Control: TimeInterval] = [:]
    private var lastTiltRun: [Control: TimeInterval] = [:]

    public init() {}

    /// `time` must come from a monotonic clock, so a clock change cannot end or extend a tilt.
    public mutating func handle(_ event: InputEvent, at time: TimeInterval,
                                actions: [Control: Action], isActive: Bool) -> Decision {
        switch event {
        case .buttonDown(let button):
            guard let control = Control(button: button) else { return Decision() }
            return press(control, actions: actions, isActive: isActive)
        case .buttonUp(let button):
            guard let control = Control(button: button) else { return Decision() }
            return release(control)
        case .scroll(let horizontal, let isContinuous):
            guard !isContinuous, let control = Control(horizontalScroll: horizontal) else { return Decision() }
            return tilt(control, at: time, actions: actions, isActive: isActive)
        }
    }

    private mutating func press(_ control: Control, actions: [Control: Action], isActive: Bool) -> Decision {
        guard isActive else {
            presses[control] = nil
            return Decision()
        }
        let action = actions[control] ?? .passThrough
        let swallow = action != .passThrough
        presses[control] = Press(swallowed: swallow, litUp: true)
        return Decision(swallow: swallow, run: swallow ? action : nil, pressed: control)
    }

    // Deliberately ignores `isActive` and the current mapping: the release must mirror its press.
    private mutating func release(_ control: Control) -> Decision {
        guard let press = presses.removeValue(forKey: control) else { return Decision() }
        return Decision(swallow: press.swallowed, released: press.litUp ? control : nil)
    }

    private mutating func tilt(_ control: Control, at time: TimeInterval,
                               actions: [Control: Action], isActive: Bool) -> Decision {
        guard isActive else {
            lastTiltEvent = [:]
            lastTiltRun = [:]
            return Decision()
        }
        let startsNewTilt = lastTiltEvent[control].map { time - $0 > Self.tiltGap } ?? true
        lastTiltEvent[control] = time

        let action = actions[control] ?? .passThrough
        guard action != .passThrough else { return Decision(pressed: control) }

        let isDue = startsNewTilt
            || (action.repeatsWhileTilted && time - (lastTiltRun[control] ?? time) >= Self.repeatInterval)
        guard isDue else { return Decision(swallow: true, pressed: control) }
        lastTiltRun[control] = time
        return Decision(swallow: true, run: action, pressed: control)
    }
}

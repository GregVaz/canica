import CanicaCore
import Dispatch
import Foundation
import Synchronization

/// What the tap calls for every event. It decides inside the lock and acts outside it, so the tap
/// thread never waits for an action or for the interface.
final class InputRouter: Sendable {
    enum Light: Equatable, Sendable {
        case pressed(Control)
        case released(Control)
        case allReleased
    }

    private struct State {
        var interpreter = InputInterpreter()
        var actions: [Control: Action] = [:]
        var isActive = false
    }

    private let state = Mutex(State())
    private let clock: @Sendable () -> TimeInterval
    private let queue: DispatchQueue
    private let runAction: @Sendable (Action) -> Void
    private let light: @Sendable (Light) -> Void

    init(clock: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         queue: DispatchQueue = DispatchQueue(label: "io.github.gregvaz.canica.actions"),
         runAction: @escaping @Sendable (Action) -> Void,
         light: @escaping @Sendable (Light) -> Void) {
        self.clock = clock
        self.queue = queue
        self.runAction = runAction
        self.light = light
    }

    /// macOS disabled the tap and some events were lost, maybe a release: turn the lights off.
    /// The interpreter's press records stay on purpose. A release that does arrive after the gap
    /// must still mirror its press, and one that never arrives is replaced by the next press.
    func eventsWereLost() {
        light(.allReleased)
    }

    /// The tap was stopped, or is about to start: what it remembered of earlier presses no longer
    /// describes what apps received, so a later release must not mirror it.
    func forgetPresses() {
        state.withLock { $0.interpreter = InputInterpreter() }
    }

    func update(actions: [Control: Action], isActive: Bool) {
        state.withLock {
            $0.actions = actions
            $0.isActive = isActive
        }
    }

    /// Returns true to swallow the event.
    func handle(_ event: InputEvent) -> Bool {
        let time = clock()
        let decision = state.withLock {
            $0.interpreter.handle(event, at: time, actions: $0.actions, isActive: $0.isActive)
        }
        if let action = decision.run {
            let runAction = runAction
            queue.async { runAction(action) }
        }
        if let control = decision.pressed { light(.pressed(control)) }
        if let control = decision.released { light(.released(control)) }
        return decision.swallow
    }
}

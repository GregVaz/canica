import Dispatch
import Foundation
import Synchronization
import Testing
import CanicaCore
@testable import Canica

private final class FakeClock: Sendable {
    let now = Mutex<TimeInterval>(0)
}

private final class Recorder: Sendable {
    let actions = Mutex<[Action]>([])
    let lights = Mutex<[InputRouter.Light]>([])
}

@Suite final class InputRouterTests {
    private let clock = FakeClock()
    private let queue = DispatchQueue(label: "test.actions")
    private let recorder = Recorder()
    init() {}

    private func makeRouter() -> InputRouter {
        let recorder = recorder
        let clock = clock
        let queue = queue
        return InputRouter(clock: { clock.now.withLock { $0 } }, queue: queue,
                           runAction: { action in recorder.actions.withLock { $0.append(action) } },
                           light: { light in recorder.lights.withLock { $0.append(light) } })
    }

    private func ranActions() -> [Action] {
        queue.sync {}
        return recorder.actions.withLock { $0 }
    }

    @Test func assignedButtonIsSwallowedAndItsActionRuns() {
        let router = makeRouter()
        router.update(actions: [.back: .mute], isActive: true)
        #expect(router.handle(.buttonDown(3)))
        #expect(ranActions() == [.mute])
        #expect(recorder.lights.withLock { $0 } == [.pressed(.back)])
    }

    @Test func unassignedButtonPassesThroughButStillLights() {
        let router = makeRouter()
        router.update(actions: [:], isActive: true)
        #expect(!router.handle(.buttonDown(3)))
        #expect(ranActions().isEmpty)
        #expect(recorder.lights.withLock { $0 } == [.pressed(.back)])
    }

    @Test func inactiveRouterPassesEverythingThrough() {
        let router = makeRouter()
        router.update(actions: [.back: .mute], isActive: false)
        #expect(!router.handle(.buttonDown(3)))
        #expect(ranActions().isEmpty)
        #expect(recorder.lights.withLock { $0 }.isEmpty)
    }

    @Test func releaseMirrorsItsPressWhenPausedOrReassignedInBetween() {
        let router = makeRouter()
        router.update(actions: [.back: .mute], isActive: true)
        #expect(router.handle(.buttonDown(3)))
        router.update(actions: [:], isActive: false)
        #expect(router.handle(.buttonUp(3)))
        #expect(recorder.lights.withLock { $0 } == [.pressed(.back), .released(.back)])
    }

    @Test func aPassedThroughPressIsReleasedThroughEvenIfNowAssigned() {
        let router = makeRouter()
        router.update(actions: [:], isActive: true)
        #expect(!router.handle(.buttonDown(3)))
        router.update(actions: [.back: .mute], isActive: true)
        #expect(!router.handle(.buttonUp(3)))
    }

    @Test func heldTiltRunsOnceAndVolumeKeepsRepeatingUsingTheClock() {
        let router = makeRouter()
        router.update(actions: [.tiltLeft: .missionControl, .tiltRight: .volumeUp], isActive: true)
        for step in 0..<5 {
            clock.now.withLock { $0 = Double(step) * 0.1 }
            #expect(router.handle(.scroll(horizontal: 1, isContinuous: false)))
            #expect(router.handle(.scroll(horizontal: -1, isContinuous: false)))
        }
        let ran = ranActions()
        #expect(ran.filter { $0 == .missionControl }.count == 1)
        #expect(ran.filter { $0 == .volumeUp }.count == 5)
    }

    @Test func trackpadScrollIsNeverIntercepted() {
        let router = makeRouter()
        router.update(actions: [.tiltLeft: .missionControl, .tiltRight: .missionControl], isActive: true)
        #expect(!router.handle(.scroll(horizontal: 4, isContinuous: true)))
        #expect(ranActions().isEmpty)
    }

    @Test func actionsRunOffTheCallingThread() {
        let ran = Mutex<Bool?>(nil)
        let queue = DispatchQueue(label: "test.off-thread")
        let router = InputRouter(clock: { 0 }, queue: queue,
                                 runAction: { _ in ran.withLock { $0 = Thread.isMainThread } },
                                 light: { _ in })
        router.update(actions: [.back: .mute], isActive: true)
        _ = router.handle(.buttonDown(3))
        queue.sync {}
        #expect(ran.withLock { $0 } == false)
    }

    @Test func slowActionDoesNotBlockHandle() {
        let gate = DispatchSemaphore(value: 0)
        let queue = DispatchQueue(label: "test.slow")
        let router = InputRouter(clock: { 0 }, queue: queue, runAction: { _ in gate.wait() }, light: { _ in })
        router.update(actions: [.back: .mute, .forward: .mute], isActive: true)
        #expect(router.handle(.buttonDown(3)))
        #expect(router.handle(.buttonDown(4)))
        gate.signal()
        gate.signal()
        queue.sync {}
    }

    @Test func callbacksRunOutsideTheLock() {
        // A callback that re-enters the router would deadlock if it ran inside the lock.
        let holder = Mutex<InputRouter?>(nil)
        let router = InputRouter(clock: { 0 }, queue: queue, runAction: { _ in },
                                 light: { _ in holder.withLock { $0 }?.update(actions: [:], isActive: false) })
        holder.withLock { $0 = router }
        router.update(actions: [.back: .mute], isActive: true)
        #expect(router.handle(.buttonDown(3)))
    }

    @Test func lostEventsTurnEveryLightOff() {
        let router = makeRouter()
        router.eventsWereLost()
        #expect(recorder.lights.withLock { $0 } == [.allReleased])
    }

    @Test func aReleaseAfterLostEventsStillMirrorsItsPress() {
        let router = makeRouter()
        router.update(actions: [.back: .mute], isActive: true)
        #expect(router.handle(.buttonDown(3)))
        router.eventsWereLost()
        #expect(router.handle(.buttonUp(3)))
    }

    @Test func aPressAfterLostEventsReplacesTheOldRecord() {
        let router = makeRouter()
        router.update(actions: [.back: .mute], isActive: true)
        #expect(router.handle(.buttonDown(3)))
        router.eventsWereLost()
        router.update(actions: [:], isActive: true)
        #expect(!router.handle(.buttonDown(3)))
        router.update(actions: [.back: .mute], isActive: true)
        #expect(!router.handle(.buttonUp(3)))
    }
}

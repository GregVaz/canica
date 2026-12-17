import Testing
@testable import CanicaCore

@Suite struct InputInterpreterTests {
    private let shortcut = Action.shortcut(KeyCombo(keyCode: 40, modifiers: [.control], keyLabel: "K"))

    private func tilt(_ interpreter: inout InputInterpreter, _ horizontal: Double, at time: Double,
                      actions: [Control: Action], isActive: Bool = true) -> Decision {
        interpreter.handle(.scroll(horizontal: horizontal, isContinuous: false), at: time,
                           actions: actions, isActive: isActive)
    }

    // MARK: Buttons

    @Test func buttonsTwoThreeAndFourAreWheelClickBackAndForward() {
        let expected: [(Int, Control)] = [(2, .wheelClick), (3, .back), (4, .forward)]
        for (button, control) in expected {
            var interpreter = InputInterpreter()
            let decision = interpreter.handle(.buttonDown(button), at: 0, actions: [control: .mute], isActive: true)
            #expect(decision == Decision(swallow: true, run: .mute, pressed: control, released: nil))
        }
    }

    @Test func otherButtonsReturnAnEmptyDecision() {
        var interpreter = InputInterpreter()
        for button in [0, 1, 5, 7] {
            let down = interpreter.handle(.buttonDown(button), at: 0, actions: [:], isActive: true)
            let up = interpreter.handle(.buttonUp(button), at: 0, actions: [:], isActive: true)
            #expect(down == Decision())
            #expect(up == Decision())
        }
    }

    @Test func anAssignedButtonIsSwallowedAndItsActionRuns() {
        var interpreter = InputInterpreter()
        let decision = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .missionControl], isActive: true)
        #expect(decision.swallow)
        #expect(decision.run == .missionControl)
        #expect(decision.pressed == .back)
    }

    @Test func aPassThroughButtonIsNotSwallowedButStillLightsUp() {
        var interpreter = InputInterpreter()
        let decision = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .passThrough], isActive: true)
        #expect(decision == Decision(swallow: false, run: nil, pressed: .back, released: nil))
    }

    @Test func anUnassignedButtonBehavesLikePassThrough() {
        var interpreter = InputInterpreter()
        let decision = interpreter.handle(.buttonDown(3), at: 0, actions: [:], isActive: true)
        #expect(decision == Decision(swallow: false, run: nil, pressed: .back, released: nil))
    }

    @Test func theReleaseOfASwallowedPressIsSwallowedAndTurnsTheLightOff() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: true)
        let release = interpreter.handle(.buttonUp(3), at: 0.1, actions: [.back: .mute], isActive: true)
        #expect(release == Decision(swallow: true, run: nil, pressed: nil, released: .back))
    }

    @Test func theReleaseOfAPassedThroughPressIsPassedThrough() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [:], isActive: true)
        let release = interpreter.handle(.buttonUp(3), at: 0.1, actions: [:], isActive: true)
        #expect(release == Decision(swallow: false, run: nil, pressed: nil, released: .back))
    }

    @Test func aReleaseIsSwallowedEvenIfTheMappingWasRemovedAfterThePress() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: true)
        let release = interpreter.handle(.buttonUp(3), at: 0.1, actions: [:], isActive: true)
        #expect(release.swallow)
        #expect(release.released == .back)
    }

    @Test func aReleaseIsPassedThroughEvenIfAMappingWasAddedAfterThePress() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [:], isActive: true)
        let release = interpreter.handle(.buttonUp(3), at: 0.1, actions: [.back: .mute], isActive: true)
        #expect(!release.swallow)
        #expect(release.run == nil)
    }

    @Test func aReleaseIsSwallowedAndTurnsTheLightOffEvenIfCanicaBecameInactive() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: true)
        let release = interpreter.handle(.buttonUp(3), at: 0.1, actions: [.back: .mute], isActive: false)
        #expect(release == Decision(swallow: true, run: nil, pressed: nil, released: .back))
    }

    @Test func aReleaseWithoutAKnownPressPassesThroughUntouched() {
        var interpreter = InputInterpreter()
        let release = interpreter.handle(.buttonUp(3), at: 0, actions: [.back: .mute], isActive: true)
        #expect(release == Decision())
    }

    @Test func aReleaseIsHandledOnlyOncePerPress() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: true)
        _ = interpreter.handle(.buttonUp(3), at: 0.1, actions: [.back: .mute], isActive: true)
        let second = interpreter.handle(.buttonUp(3), at: 0.2, actions: [.back: .mute], isActive: true)
        #expect(second == Decision())
    }

    @Test func buttonsKeepTheirDecisionsIndependently() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: true)
        _ = interpreter.handle(.buttonDown(4), at: 0, actions: [:], isActive: true)
        let back = interpreter.handle(.buttonUp(3), at: 0.1, actions: [:], isActive: true)
        let forward = interpreter.handle(.buttonUp(4), at: 0.1, actions: [:], isActive: true)
        #expect(back.swallow)
        #expect(!forward.swallow)
    }

    @Test func whenInactiveAPressPassesThroughAndDoesNotLightUp() {
        var interpreter = InputInterpreter()
        let decision = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: false)
        #expect(decision == Decision())
    }

    @Test func theReleaseOfAPressMadeWhileInactivePassesThroughWithoutLight() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: false)
        let release = interpreter.handle(.buttonUp(3), at: 0.1, actions: [.back: .mute], isActive: true)
        #expect(release == Decision())
    }

    @Test func aPressWhileInactiveDefinesItsOwnReleaseEvenAfterALostRelease() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: true)
        _ = interpreter.handle(.buttonDown(3), at: 1, actions: [.back: .mute], isActive: false)
        let release = interpreter.handle(.buttonUp(3), at: 1.1, actions: [.back: .mute], isActive: true)
        #expect(release == Decision())
    }

    @Test func theLatestOfTwoPressesWithoutAReleaseDefinesTheRelease() {
        var interpreter = InputInterpreter()
        _ = interpreter.handle(.buttonDown(3), at: 0, actions: [.back: .mute], isActive: true)
        _ = interpreter.handle(.buttonDown(3), at: 1, actions: [:], isActive: true)
        let release = interpreter.handle(.buttonUp(3), at: 1.1, actions: [.back: .mute], isActive: true)
        #expect(release == Decision(swallow: false, run: nil, pressed: nil, released: .back))
    }

    // MARK: Tilt

    @Test func theSignOfHorizontalScrollMapsToTiltDirection() {
        let actions: [Control: Action] = [.tiltLeft: .mute, .tiltRight: .playPause]
        var interpreter = InputInterpreter()
        #expect(tilt(&interpreter, -1, at: 0, actions: actions).pressed == .tiltRight)
        #expect(tilt(&interpreter, 1, at: 0, actions: actions).pressed == .tiltLeft)
    }

    @Test func continuousScrollReturnsAnEmptyDecision() {
        var interpreter = InputInterpreter()
        let decision = interpreter.handle(.scroll(horizontal: 3, isContinuous: true), at: 0,
                                          actions: [.tiltLeft: .mute], isActive: true)
        #expect(decision == Decision())
    }

    @Test func zeroHorizontalScrollReturnsAnEmptyDecision() {
        var interpreter = InputInterpreter()
        #expect(tilt(&interpreter, 0, at: 0, actions: [.tiltLeft: .mute, .tiltRight: .mute]) == Decision())
    }

    @Test func anAssignedTiltRunsItsActionOnTheFirstEventAndSwallowsIt() {
        var interpreter = InputInterpreter()
        let decision = tilt(&interpreter, 1, at: 0, actions: [.tiltLeft: .missionControl])
        #expect(decision == Decision(swallow: true, run: .missionControl, pressed: .tiltLeft, released: nil))
    }

    @Test func aPassThroughTiltIsNotSwallowedButStillLightsUp() {
        var interpreter = InputInterpreter()
        let decision = tilt(&interpreter, 1, at: 0, actions: [.tiltLeft: .passThrough])
        #expect(decision == Decision(swallow: false, run: nil, pressed: .tiltLeft, released: nil))
    }

    @Test func anUnassignedTiltPassesThroughAndLightsUp() {
        var interpreter = InputInterpreter()
        let decision = tilt(&interpreter, 1, at: 0, actions: [:])
        #expect(decision == Decision(swallow: false, run: nil, pressed: .tiltLeft, released: nil))
    }

    @Test func aHeldTiltSwallowsEveryEventButRunsASingleActionOnce() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltLeft: .missionControl]
        var runs = 0
        for step in 0..<20 {
            let decision = tilt(&interpreter, 1, at: Double(step) * 0.05, actions: actions)
            #expect(decision.swallow)
            #expect(decision.pressed == .tiltLeft)
            if decision.run != nil { runs += 1 }
        }
        #expect(runs == 1)
    }

    @Test func aShortcutOnATiltRunsOncePerHold() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltLeft: shortcut]
        let runs = (0..<10).map { tilt(&interpreter, 1, at: Double($0) * 0.1, actions: actions).run }
        #expect(runs.compactMap { $0 } == [shortcut])
    }

    @Test func aNewHoldRunsAgainAfterMoreThanThreeTenthsOfASecondWithoutEvents() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltLeft: .missionControl]
        _ = tilt(&interpreter, 1, at: 0, actions: actions)
        _ = tilt(&interpreter, 1, at: 0.1, actions: actions)
        let again = tilt(&interpreter, 1, at: 0.5, actions: actions)
        #expect(again.run == .missionControl)
    }

    @Test func theGapIsMeasuredFromTheLastEventNotFromTheLastRun() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltLeft: .missionControl]
        _ = tilt(&interpreter, 1, at: 0, actions: actions)
        // Events 0.25 s apart: each gap is under 0.3 s, though 0.5 s passed since the run.
        _ = tilt(&interpreter, 1, at: 0.25, actions: actions)
        let third = tilt(&interpreter, 1, at: 0.5, actions: actions)
        #expect(third.run == nil)
    }

    @Test func theGapIsMeasuredFromTheLastEventEvenWhenTheActionWasPassThrough() {
        var interpreter = InputInterpreter()
        _ = tilt(&interpreter, 1, at: 0, actions: [:])
        let decision = tilt(&interpreter, 1, at: 0.1, actions: [.tiltLeft: .missionControl])
        #expect(decision.run == nil)
    }

    @Test func volumeActionsRepeatNoMoreOftenThanEveryEightyMilliseconds() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltRight: .volumeUp]
        var runTimes: [Double] = []
        for step in 0...40 {
            let time = Double(step) * 0.02
            if tilt(&interpreter, -1, at: time, actions: actions).run == .volumeUp { runTimes.append(time) }
        }
        #expect(runTimes.first == 0)
        #expect(runTimes.count > 5)
        for (earlier, later) in zip(runTimes, runTimes.dropFirst()) {
            #expect(later - earlier >= 0.08 - 1e-9)
        }
    }

    @Test func volumeDownAlsoRepeats() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltLeft: .volumeDown]
        _ = tilt(&interpreter, 1, at: 0, actions: actions)
        #expect(tilt(&interpreter, 1, at: 0.05, actions: actions).run == nil)
        #expect(tilt(&interpreter, 1, at: 0.1, actions: actions).run == .volumeDown)
    }

    @Test func eachDirectionKeepsItsOwnTiming() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltLeft: .missionControl, .tiltRight: .showDesktop]
        let left = tilt(&interpreter, 1, at: 0, actions: actions)
        let right = tilt(&interpreter, -1, at: 0.01, actions: actions)
        #expect(left.run == .missionControl)
        #expect(right.run == .showDesktop)
    }

    @Test func tiltingTheOtherWayDoesNotRestartTheFirstDirection() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltLeft: .missionControl, .tiltRight: .showDesktop]
        _ = tilt(&interpreter, 1, at: 0, actions: actions)
        _ = tilt(&interpreter, -1, at: 0.05, actions: actions)
        let left = tilt(&interpreter, 1, at: 0.1, actions: actions)
        #expect(left.run == nil)
    }

    @Test func whenInactiveATiltPassesThroughAndDoesNotLightUp() {
        var interpreter = InputInterpreter()
        let decision = tilt(&interpreter, 1, at: 0, actions: [.tiltLeft: .mute], isActive: false)
        #expect(decision == Decision())
    }

    @Test func aTiltInProgressIsForgottenWhileInactiveSoItCountsAsNewAfterwards() {
        var interpreter = InputInterpreter()
        let actions: [Control: Action] = [.tiltLeft: .mute]
        _ = tilt(&interpreter, 1, at: 0, actions: actions)
        _ = tilt(&interpreter, 1, at: 0.1, actions: actions, isActive: false)
        let resumed = tilt(&interpreter, 1, at: 0.15, actions: actions)
        #expect(resumed.run == .mute)
    }
}

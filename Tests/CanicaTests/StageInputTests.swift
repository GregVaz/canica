import CanicaCore
import CoreGraphics
import Testing
@testable import Canica

@Suite struct StageClicksTests {
    private let here = CGPoint(x: 100, y: 100)

    @Test func aShortStillPressIsAClickThatWaitsForASecondOne() {
        var clicks = StageClicks()
        #expect(clicks.released(press: here, travel: 1, held: 0.08, at: 10) == .wait)
        #expect(clicks.due(at: 10.1) == nil, "still inside the window")
        #expect(clicks.due(at: 10.31) == here, "a click nobody followed picks where it was made")
        #expect(clicks.due(at: 11) == nil, "and only once")
    }

    @Test func aDragIsNeverAClick() {
        var clicks = StageClicks()
        #expect(clicks.released(press: here, travel: StageClicks.slop + 1, held: 0.2, at: 10) == .ignored)
        #expect(clicks.due(at: 11) == nil)
        // Even a short one that comes right after a click: it cancels that click.
        _ = clicks.released(press: here, travel: 0, held: 0.05, at: 20)
        #expect(clicks.released(press: here, travel: 9, held: 0.05, at: 20.1) == .ignored)
        #expect(clicks.due(at: 21) == nil)
    }

    @Test func aPressHeldForLongIsNotAClick() {
        var clicks = StageClicks()
        #expect(clicks.released(press: here, travel: 0, held: StageClicks.longestPress + 0.1, at: 10) == .ignored)
    }

    @Test func twoClicksCloseInTimeAndPlaceGoHomeAndPickNothing() {
        var clicks = StageClicks()
        _ = clicks.released(press: here, travel: 0, held: 0.05, at: 10)
        #expect(clicks.released(press: CGPoint(x: 104, y: 98), travel: 1, held: 0.05, at: 10.2) == .home)
        #expect(clicks.due(at: 11) == nil, "the first click does not pick after all")
    }

    @Test func twoClicksFarApartInTimeOrPlaceAreTwoSeparateClicks() {
        var clicks = StageClicks()
        _ = clicks.released(press: here, travel: 0, held: 0.05, at: 10)
        #expect(clicks.released(press: here, travel: 0, held: 0.05, at: 10.9) == .wait, "too late for a double click")
        _ = clicks.due(at: 12)
        _ = clicks.released(press: here, travel: 0, held: 0.05, at: 20)
        #expect(clicks.released(press: CGPoint(x: 160, y: 100), travel: 0, held: 0.05, at: 20.1) == .wait, "too far away")
    }

    @Test func aThirdClickStartsOver() {
        var clicks = StageClicks()
        _ = clicks.released(press: here, travel: 0, held: 0.05, at: 10)
        _ = clicks.released(press: here, travel: 0, held: 0.05, at: 10.1)
        #expect(clicks.released(press: here, travel: 0, held: 0.05, at: 10.2) == .wait)
    }
}

@Suite @MainActor struct StageInputTests {
    private func input(_ now: @escaping @MainActor () -> Double = { 0 }) -> StageInput {
        StageInput(stepDelay: .zero, clickDelay: .zero, clock: now)
    }

    @Test func draggingTurnsTheModelOnlyOnceThePointerHasMoved() {
        let input = input()
        input.moved(by: CGSize(width: 2, height: 1))
        #expect(input.camera == .start && !input.isTurning, "a press that has not moved is not a turn")
        input.moved(by: CGSize(width: 40, height: 10))
        #expect(input.camera != .start && input.isTurning)
        input.released(at: .zero) { _ in }
        #expect(!input.isTurning)
    }

    @Test func aDragThatEndsNearWhereItStartedPicksNothing() async {
        let picked = Box<[CGPoint]>([])
        let time = Box(0.0)
        let input = input { time.value }
        input.moved(by: CGSize(width: 30, height: 0))
        input.moved(by: CGSize(width: 1, height: 0))
        time.value = 0.3
        input.released(at: CGPoint(x: 5, y: 5)) { picked.value.append($0) }
        time.value = 5
        await input.waiting?.value
        #expect(picked.value.isEmpty)
    }

    @Test func aClickPicksOnceTheDoubleClickWindowIsOver() async {
        let picked = Box<[CGPoint]>([])
        let time = Box(0.0)
        let input = input { time.value }
        input.moved(by: .zero)
        time.value = 0.05
        input.released(at: CGPoint(x: 5, y: 5)) { picked.value.append($0) }
        time.value = 0.1
        await input.waiting?.value
        #expect(picked.value.isEmpty, "the window is not over yet")

        time.value = 2
        input.moved(by: .zero)
        input.released(at: CGPoint(x: 70, y: 5)) { picked.value.append($0) }
        time.value = 2 + StageClicks.doubleClickWindow + 0.01
        await input.waiting?.value
        #expect(picked.value == [CGPoint(x: 70, y: 5)])
    }

    @Test func aDragThatStartsWhileAClickWaitsCancelsThatClick() async {
        let picked = Box<[CGPoint]>([])
        let time = Box(0.0)
        let input = input { time.value }
        input.moved(by: .zero)
        time.value = 0.05
        input.released(at: CGPoint(x: 5, y: 5)) { picked.value.append($0) }
        time.value = 0.1
        input.moved(by: CGSize(width: 30, height: 0))
        time.value = 0.5
        await input.waiting?.value
        #expect(picked.value.isEmpty, "the first click must not pick in the middle of the drag")
    }

    @Test func leavingTheViewMidDragLeavesNoDraftBehind() {
        let input = input()
        input.moved(by: CGSize(width: 40, height: 0))
        #expect(input.isTurning)
        input.stop()
        #expect(!input.isTurning)
        input.moved(by: CGSize(width: 1, height: 0))
        #expect(!input.isTurning, "the slop starts over")
    }

    @Test func aDoubleClickGoesHomeAndOpensNothing() async {
        let picked = Box<[CGPoint]>([])
        let time = Box(0.0)
        let input = input { time.value }
        input.moved(by: CGSize(width: 40, height: 10))
        input.released(at: .zero) { _ in }
        input.moved(by: .zero)
        time.value = 0.05
        input.released(at: CGPoint(x: 5, y: 5)) { picked.value.append($0) }
        time.value = 0.15
        input.moved(by: .zero)
        input.released(at: CGPoint(x: 6, y: 5)) { picked.value.append($0) }
        #expect(input.isGoingHome, "the second click goes home")
        time.value = 5
        await input.waiting?.value
        await input.homing?.value
        #expect(picked.value.isEmpty && input.camera == .start, "and nothing is picked")
    }

    @Test func goingHomeWithoutAnimationLeavesNothingTurning() {
        let input = input()
        input.moved(by: CGSize(width: 50, height: 20))
        input.released(at: .zero) { _ in }
        input.goHome(animated: false)
        #expect(input.camera == .start && !input.isTurning, "pictures go back to final quality at once")
    }

    @Test func goingHomeWithAnimationEndsAtTheStartAndIsNoLongerTurning() async {
        let input = input()
        input.moved(by: CGSize(width: 50, height: 20))
        input.released(at: .zero) { _ in }
        input.goHome(animated: true)
        #expect(input.isTurning)
        await input.homing?.value
        #expect(input.camera == .start && !input.isTurning)
    }

    @Test func aDragThatInterruptsTheTripHomeOrAnotherTripLeavesTheStateRight() async {
        let input = input()
        input.moved(by: CGSize(width: 50, height: 20))
        input.released(at: .zero) { _ in }
        input.goHome(animated: true)
        input.goHome(animated: true)
        await input.homing?.value
        #expect(!input.isTurning, "the older trip ending late does not switch the newer one off, nor leave it on")

        input.goHome(animated: true)
        input.moved(by: CGSize(width: 30, height: 0))
        #expect(input.isTurning && !input.isGoingHome)
        input.released(at: .zero) { _ in }
        #expect(!input.isTurning)
    }

    @Test func leavingTheViewStopsTheTripHome() async {
        let input = input()
        input.moved(by: CGSize(width: 50, height: 20))
        input.released(at: .zero) { _ in }
        input.goHome(animated: true)
        input.stop()
        #expect(!input.isTurning)
    }
}

@Suite struct ResizeSettlingTests {
    @Test func aSizeThatChangesIsAResizeUntilItSettles() {
        var resizing = ResizeSettling()
        let first = CGSize(width: 400, height: 300), second = CGSize(width: 420, height: 310)
        #expect(!resizing.isResizing(to: first), "the first size is no resize")
        resizing.settle(first)
        #expect(!resizing.isResizing(to: first))
        #expect(resizing.isResizing(to: second))
        #expect(resizing.isResizing(to: CGSize(width: 430, height: 310)), "still changing")
        resizing.settle(second)
        #expect(!resizing.isResizing(to: second))
    }
}

private final class Box<T> {
    var value: T
    init(_ value: T) { self.value = value }
}

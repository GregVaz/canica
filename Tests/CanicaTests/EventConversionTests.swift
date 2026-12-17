import AppKit
import CoreGraphics
import Testing
import CanicaCore
@testable import Canica

/// Every event here is synthetic and never posted.
@Suite struct EventConversionTests {
    private func mouse(_ type: CGEventType, button: Int64) -> CGEvent {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .center)!
        event.setIntegerValueField(.mouseEventButtonNumber, value: button)
        return event
    }

    private func scroll(horizontal: Double = 0, vertical: Double = 0, continuous: Bool = false) -> CGEvent {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                            wheel1: 0, wheel2: 0, wheel3: 0)!
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: vertical)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: horizontal)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
        return event
    }

    private func convert(_ type: CGEventType, _ event: CGEvent, inverted: Bool = false) -> InputEvent? {
        EventTap.inputEvent(type: type, event: event, isDirectionInverted: inverted)
    }

    @Test func buttonNumbersComeFromTheEvent() {
        for button: Int64 in [2, 3, 4, 7] {
            #expect(convert(.otherMouseDown, mouse(.otherMouseDown, button: button)) == .buttonDown(Int(button)))
            #expect(convert(.otherMouseUp, mouse(.otherMouseUp, button: button)) == .buttonUp(Int(button)))
        }
    }

    @Test func horizontalScrollKeepsItsSignAndLineWheelIsNotContinuous() {
        #expect(convert(.scrollWheel, scroll(horizontal: -2)) == .scroll(horizontal: -2, isContinuous: false))
        #expect(convert(.scrollWheel, scroll(horizontal: 3)) == .scroll(horizontal: 3, isContinuous: false))
    }

    @Test func continuousFlagIsReported() {
        #expect(convert(.scrollWheel, scroll(horizontal: -2, continuous: true))
            == .scroll(horizontal: -2, isContinuous: true))
    }

    @Test func lineDeltaIsUsedWhenFixedPointDeltaIsZero() {
        let event = scroll()
        // Setting the line delta also fills the fixed-point one, so clear it afterwards.
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 4)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 0)
        #expect(convert(.scrollWheel, event) == .scroll(horizontal: 4, isContinuous: false))
    }

    @Test func fractionalFixedPointDeltaIsKept() {
        // The line delta would round 1.5 to 1.
        #expect(convert(.scrollWheel, scroll(horizontal: 1.5)) == .scroll(horizontal: 1.5, isContinuous: false))
    }

    @Test func naturalScrollingIsUndone() {
        #expect(convert(.scrollWheel, scroll(horizontal: -2), inverted: true)
            == .scroll(horizontal: 2, isContinuous: false))
    }

    @Test func aScrollWithAVerticalPartIsNotATilt() {
        #expect(convert(.scrollWheel, scroll(horizontal: -2, vertical: 1)) == nil)
        let lineOnly = scroll(horizontal: -2)
        lineOnly.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 1)
        #expect(convert(.scrollWheel, lineOnly) == nil)
    }

    @Test func aScrollWithShiftHeldIsNotATilt() {
        let event = scroll(horizontal: -2)
        event.flags = .maskShift
        #expect(convert(.scrollWheel, event) == nil)
    }

    @Test func aPureVerticalScrollIsNotATilt() {
        #expect(convert(.scrollWheel, scroll(vertical: 3)) == nil)
    }

    @Test func eventsWithCanicasMarkerAreIgnored() {
        for (type, event) in [(CGEventType.otherMouseDown, mouse(.otherMouseDown, button: 3)),
                              (.otherMouseUp, mouse(.otherMouseUp, button: 3)),
                              (.scrollWheel, scroll(horizontal: -2))] {
            event.setIntegerValueField(.eventSourceUserData, value: EventTap.marker)
            #expect(convert(type, event) == nil)
        }
    }

    @Test func unrelatedEventTypesAreIgnored() {
        #expect(convert(.mouseMoved, mouse(.mouseMoved, button: 0)) == nil)
    }

    @Test func theTapRequestsExactlyTheThreeEventTypes() {
        let expected = (1 << CGEventType.otherMouseDown.rawValue) | (1 << CGEventType.otherMouseUp.rawValue)
            | (1 << CGEventType.scrollWheel.rawValue)
        #expect(EventTap.eventMask == CGEventMask(expected))
    }

    @Test func directionFlagCanBeReadFromANonMainThread() async {
        let event = scroll(horizontal: -2)
        let value = await Task.detached { EventTap.isDirectionInverted(event) }.value
        #expect(value == false)
    }
}

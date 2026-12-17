import Testing
import CanicaCore
@testable import Canica

@Suite struct DeviceTrackerTests {
    @Test func nothingIsConnectedAtFirst() {
        #expect(DeviceTracker().connected == nil)
    }

    @Test func oneMouseWithSeveralServicesStaysConnectedUntilTheLastOneGoes() {
        var tracker = DeviceTracker()
        tracker.add(entryID: 1, model: .mxErgo)
        tracker.add(entryID: 2, model: .mxErgo)
        #expect(tracker.connected == .mxErgo)
        tracker.remove(entryID: 1)
        #expect(tracker.connected == .mxErgo)
        tracker.remove(entryID: 2)
        #expect(tracker.connected == nil)
    }

    @Test func theSameServiceReportedTwiceCountsOnce() {
        var tracker = DeviceTracker()
        tracker.add(entryID: 1, model: .mxErgo)
        tracker.add(entryID: 1, model: .mxErgo)
        tracker.remove(entryID: 1)
        #expect(tracker.connected == nil)
    }

    @Test func removingAnUnknownServiceChangesNothing() {
        var tracker = DeviceTracker()
        tracker.add(entryID: 1, model: .mxErgo)
        tracker.remove(entryID: 99)
        #expect(tracker.connected == .mxErgo)
    }
}

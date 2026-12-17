import Foundation
import Synchronization
import Testing
import CanicaCore
@testable import Canica

private final class FakeTap: EventTapping, @unchecked Sendable {
    var startResults: [Bool]
    var starts = 0
    var stops = 0
    var handler: (@Sendable (InputEvent) -> Bool)?
    var interrupted: (@Sendable () -> Void)?
    init(startResults: [Bool]) { self.startResults = startResults }
    func start() -> Bool {
        starts += 1
        return startResults.isEmpty ? true : startResults.removeFirst()
    }
    func stop() { stops += 1 }
}

@MainActor private final class FakeWatcher: DeviceWatching {
    var onChange: ((MouseModel?) -> Void)?
    var started = false
    func start() { started = true }
    func connect(_ mouse: MouseModel?) { onChange?(mouse) }
}

private final class Ran: Sendable {
    let actions = Mutex<[Action]>([])
}

@MainActor private final class Flag {
    var value: Bool
    init(_ value: Bool) { self.value = value }
}

@MainActor private final class Counter {
    var value = 0
}

@MainActor private final class Harness {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("canica-tests-\(UUID().uuidString)")
    let tap: FakeTap
    let watcher = FakeWatcher()
    let trusted: Flag
    let ran = Ran()
    let prompts = Counter()
    let model: AppModel

    var fileURL: URL { folder.appendingPathComponent("config.json") }

    init(trusted: Bool = true, tapStarts: [Bool] = [], store: SettingsStore? = nil) {
        let flag = Flag(trusted)
        self.trusted = flag
        let tap = FakeTap(startResults: tapStarts)
        self.tap = tap
        let ran = ran
        let prompts = prompts
        model = AppModel(
            store: store ?? SettingsStore(fileURL: folder.appendingPathComponent("config.json")),
            makeTap: { handler, interrupted in tap.handler = handler; tap.interrupted = interrupted; return tap },
            watcher: watcher,
            isTrusted: { flag.value },
            promptForAccess: { prompts.value += 1 },
            runAction: { action in ran.actions.withLock { $0.append(action) } },
            tiltLightDuration: .milliseconds(30))
    }

    /// Starts the model with a connected MX Ergo, which is what most tests need.
    func startConnected() {
        model.start()
        watcher.connect(.mxErgo)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor @Suite struct AppModelTests {
    // MARK: Start-up and permission

    @Test func nothingAsksMacOSForAccessUntilThePersonClicks() {
        let harness = Harness(trusted: false)
        harness.model.start()
        harness.model.refreshPermission()
        #expect(harness.prompts.value == 0)
    }

    @Test func theFirstClickAsksMacOSAndLeavesTheSettingsToItsDialog() {
        let harness = Harness(trusted: false)
        harness.model.start()
        #expect(harness.model.requestAccess() == .askedMacOS)
        #expect(harness.prompts.value == 1)
    }

    @Test func laterClicksOpenTheSettingsWithoutAskingAgain() {
        let harness = Harness(trusted: false)
        harness.model.start()
        _ = harness.model.requestAccess()
        #expect(harness.model.requestAccess() == .openSettings)
        #expect(harness.prompts.value == 1)
    }

    @Test func aStaleGrantGoesStraightToTheSettings() {
        let harness = Harness(trusted: true, tapStarts: [false])
        harness.model.start()
        #expect(harness.model.requestAccess() == .openSettings)
        #expect(harness.prompts.value == 0)
    }

    @Test func startingWithPermissionStartsTheTapAndTheWatcher() {
        let harness = Harness()
        harness.model.start()
        #expect(harness.model.hasPermission)
        #expect(harness.tap.starts == 1)
        #expect(harness.watcher.started)
    }

    @Test func withoutPermissionTheTapIsNotStartedUntilItIsGranted() {
        let harness = Harness(trusted: false)
        harness.model.start()
        #expect(!harness.model.hasPermission)
        #expect(harness.tap.starts == 0)
        harness.trusted.value = true
        harness.model.refreshPermission()
        #expect(harness.model.hasPermission)
        #expect(harness.tap.starts == 1)
    }

    @Test func permissionIsPolledEverySecondWhileMissingAndEveryFiveWhileGranted() {
        let harness = Harness(trusted: false)
        #expect(harness.model.permissionPollInterval == .seconds(1))
        harness.trusted.value = true
        harness.model.refreshPermission()
        #expect(harness.model.permissionPollInterval == .seconds(5))
    }

    @Test func withdrawnPermissionStopsTheTapAndClearsTheLights() {
        let harness = Harness()
        harness.startConnected()
        harness.model.apply(.pressed(.back))
        harness.trusted.value = false
        harness.model.refreshPermission()
        #expect(!harness.model.hasPermission)
        #expect(harness.tap.stops == 1)
        #expect(harness.model.litControls.isEmpty)
    }

    @Test func aPressRememberedBeforeTheTapWasStoppedDoesNotSwallowALaterRelease() throws {
        let harness = Harness()
        harness.startConnected()
        harness.model.assign(.missionControl, to: .back)
        let handler = try #require(harness.tap.handler)
        #expect(handler(.buttonDown(3)), "the press is swallowed and remembered")
        harness.trusted.value = false
        harness.model.refreshPermission()
        harness.trusted.value = true
        harness.model.refreshPermission()
        #expect(!handler(.buttonUp(3)), "its release belongs to a press the tap never saw")
    }

    @Test func aTapThatMacOSDisabledForAMomentStillMirrorsALateRelease() throws {
        let harness = Harness()
        harness.startConnected()
        harness.model.assign(.missionControl, to: .back)
        let handler = try #require(harness.tap.handler)
        #expect(handler(.buttonDown(3)))
        let interrupted = try #require(harness.tap.interrupted)
        interrupted()
        #expect(handler(.buttonUp(3)))
    }

    @Test func grantedPermissionWithATapThatFailsIsNotListeningUntilARetryWorks() {
        let harness = Harness(tapStarts: [false, true])
        harness.model.start()
        #expect(harness.model.hasPermission)
        #expect(!harness.model.isListening)
        harness.model.refreshPermission()
        #expect(harness.model.isListening)
    }

    @Test func withdrawnPermissionIsNotListening() {
        let harness = Harness()
        harness.model.start()
        #expect(harness.model.isListening)
        harness.trusted.value = false
        harness.model.refreshPermission()
        #expect(!harness.model.isListening)
    }

    @Test func anInterruptedTapTurnsLightsOffAndChecksThePermissionAtOnce() async throws {
        let harness = Harness()
        harness.startConnected()
        harness.model.apply(.pressed(.back))
        harness.trusted.value = false
        let interrupted = try #require(harness.tap.interrupted)
        interrupted()
        await waitUntil { !harness.model.hasPermission }
        #expect(!harness.model.hasPermission)
        #expect(harness.model.litControls.isEmpty)
        #expect(harness.tap.stops == 1)
    }

    @Test func allReleasedTurnsEveryLightOff() {
        let harness = Harness()
        harness.startConnected()
        harness.model.apply(.pressed(.back))
        harness.model.apply(.pressed(.tiltLeft))
        harness.model.apply(.allReleased)
        #expect(harness.model.litControls.isEmpty)
    }

    @Test func aTapThatFailedToStartIsRetriedOnTheNextCheck() {
        let harness = Harness(tapStarts: [false, true])
        harness.model.start()
        #expect(harness.tap.starts == 1)
        harness.model.refreshPermission()
        #expect(harness.tap.starts == 2)
        harness.model.refreshPermission()
        #expect(harness.tap.starts == 2)
    }

    // MARK: Routing

    @Test func nothingIsInterceptedWithoutAConnectedMouse() throws {
        let harness = Harness()
        harness.model.start()
        harness.model.assign(.mute, to: .back)
        let handler = try #require(harness.tap.handler)
        #expect(!handler(.buttonDown(3)))
    }

    @Test func nothingIsInterceptedWithoutPermission() throws {
        let harness = Harness(trusted: false)
        harness.model.start()
        harness.watcher.connect(.mxErgo)
        harness.model.assign(.mute, to: .back)
        let handler = try #require(harness.tap.handler)
        #expect(!handler(.buttonDown(3)))
    }

    @Test func assigningUpdatesTheRouterAtOnce() throws {
        let harness = Harness()
        harness.startConnected()
        let handler = try #require(harness.tap.handler)
        #expect(!handler(.buttonDown(3)))
        #expect(!handler(.buttonUp(3)))
        harness.model.assign(.mute, to: .back)
        #expect(handler(.buttonDown(3)))
        #expect(handler(.buttonUp(3)))
    }

    @Test func pausingUpdatesTheRouterAtOnceAndResumingRestoresIt() throws {
        let harness = Harness()
        harness.startConnected()
        harness.model.assign(.mute, to: .back)
        let handler = try #require(harness.tap.handler)
        harness.model.isPaused = true
        #expect(!handler(.buttonDown(3)))
        #expect(!handler(.buttonUp(3)))
        harness.model.isPaused = false
        #expect(handler(.buttonDown(3)))
        #expect(handler(.buttonUp(3)))
    }

    @Test func pressedButtonIsReleasedEvenIfPausedBetween() throws {
        let harness = Harness()
        harness.startConnected()
        harness.model.assign(.mute, to: .back)
        let handler = try #require(harness.tap.handler)
        #expect(handler(.buttonDown(3)))
        harness.model.isPaused = true
        #expect(handler(.buttonUp(3)))
    }

    @Test func disconnectingTheMouseStopsInterceptingButStillMirrorsTheRelease() throws {
        let harness = Harness()
        harness.startConnected()
        harness.model.assign(.mute, to: .back)
        let handler = try #require(harness.tap.handler)
        #expect(handler(.buttonDown(3)))
        harness.watcher.connect(nil)
        #expect(handler(.buttonUp(3)))
        #expect(!handler(.buttonDown(3)))
    }

    @Test func theAssignedActionRunsThroughTheInjectedRunner() async throws {
        let harness = Harness()
        harness.startConnected()
        harness.model.assign(.mute, to: .back)
        let handler = try #require(harness.tap.handler)
        _ = handler(.buttonDown(3))
        await waitUntil { harness.ran.actions.withLock { $0 } == [.mute] }
        #expect(harness.ran.actions.withLock { $0 } == [.mute])
    }

    // MARK: Settings

    @Test func actionsDefaultToPassThrough() {
        let harness = Harness()
        harness.startConnected()
        for control in Control.allCases { #expect(harness.model.action(for: control) == .passThrough) }
    }

    @Test func assignedActionsAreSavedAndLoadedByTheNextModel() {
        let first = Harness()
        first.startConnected()
        first.model.assign(.playPause, to: .forward)
        first.model.isPaused = true
        #expect(first.model.saveError == nil)
        #expect(first.model.action(for: .forward) == .playPause)

        let second = Harness(store: SettingsStore(fileURL: first.fileURL))
        #expect(second.model.action(for: .forward) == .playPause)
        #expect(second.model.isPaused)
    }

    @Test func aFailedSaveKeepsTheChangeInMemoryAndExposesTheError() throws {
        let blocker = FileManager.default.temporaryDirectory.appendingPathComponent("canica-blocker-\(UUID().uuidString)")
        try Data().write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }
        let harness = Harness(store: SettingsStore(fileURL: blocker.appendingPathComponent("config.json")))
        harness.startConnected()
        harness.model.assign(.mute, to: .back)
        #expect(harness.model.action(for: .back) == .mute)
        #expect(harness.model.saveError != nil)
    }

    @Test func aLaterSuccessfulSaveClearsTheError() throws {
        let harness = Harness()
        harness.startConnected()
        harness.model.saveError = "old"
        harness.model.assign(.mute, to: .back)
        #expect(harness.model.saveError == nil)
    }

    @Test func creatingTheModelNeverWritesTheFile() {
        let harness = Harness()
        harness.startConnected()
        #expect(!FileManager.default.fileExists(atPath: harness.fileURL.path))
    }

    // MARK: Lights

    @Test func aButtonStaysLitUntilItsRelease() {
        let harness = Harness()
        harness.startConnected()
        harness.model.apply(.pressed(.back))
        #expect(harness.model.litControls == [.back])
        harness.model.apply(.released(.back))
        #expect(harness.model.litControls.isEmpty)
    }

    @Test func aTiltLightTurnsOffAfterTheLastTiltEvent() async {
        let harness = Harness()
        harness.startConnected()
        harness.model.apply(.pressed(.tiltLeft))
        try? await Task.sleep(for: .milliseconds(20))
        harness.model.apply(.pressed(.tiltLeft))
        try? await Task.sleep(for: .milliseconds(20))
        #expect(harness.model.litControls == [.tiltLeft])
        await waitUntil { harness.model.litControls.isEmpty }
        #expect(harness.model.litControls.isEmpty)
    }

    @Test func disconnectingTheMouseTurnsEveryLightOff() {
        let harness = Harness()
        harness.startConnected()
        harness.model.apply(.pressed(.back))
        harness.model.apply(.pressed(.tiltRight))
        harness.watcher.connect(nil)
        #expect(harness.model.litControls.isEmpty)
        #expect(harness.model.connectedMouse == nil)
    }

    @Test func lightsFromTheTapReachTheModelOnTheMainActor() async throws {
        let harness = Harness()
        harness.startConnected()
        let handler = try #require(harness.tap.handler)
        _ = handler(.buttonDown(3))
        await waitUntil { harness.model.litControls == [.back] }
        #expect(harness.model.litControls == [.back])
        _ = handler(.buttonUp(3))
        await waitUntil { harness.model.litControls.isEmpty }
        #expect(harness.model.litControls.isEmpty)
    }

    @Test func nothingIsSelectedAtFirst() {
        #expect(Harness().model.selectedControl == nil)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
    }
}

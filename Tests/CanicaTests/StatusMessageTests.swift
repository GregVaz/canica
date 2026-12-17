import Testing
@testable import Canica

@Suite struct StatusMessageTests {
    private func message(permission: Bool = true, listening: Bool = true, saveError: String? = nil,
                         connected: Bool = true) -> StatusMessage {
        StatusMessage(hasPermission: permission, isListening: listening, saveError: saveError, isConnected: connected)
    }

    @Test func nothingWrongShowsTheHint() {
        #expect(message() == .hint)
    }

    @Test func missingPermissionBeatsEverythingElse() {
        #expect(message(permission: false, listening: false, saveError: "disk full", connected: false) == .needsPermission)
    }

    @Test func grantedButNotListeningIsTheStaleGrant() {
        #expect(message(listening: false, saveError: "disk full", connected: false) == .permissionNotWorking)
    }

    @Test func aFailedSaveBeatsAMissingMouse() {
        #expect(message(saveError: "disk full", connected: false) == .saveFailed(reason: "disk full"))
    }

    @Test func noMouseIsTheLastProblem() {
        #expect(message(connected: false) == .noMouse)
    }

    @Test func onlyThePermissionProblemsOfferTheSettingsButton() {
        #expect(StatusMessage.needsPermission.opensAccessibilitySettings)
        #expect(StatusMessage.permissionNotWorking.opensAccessibilitySettings)
        #expect(!StatusMessage.saveFailed(reason: "x").opensAccessibilitySettings)
        #expect(!StatusMessage.noMouse.opensAccessibilitySettings)
        #expect(!StatusMessage.hint.opensAccessibilitySettings)
    }

    @Test func theConnectionLineFollowsThePermissionFirst() {
        #expect(ConnectionLine(hasPermission: false, isListening: false, mouseName: "MX Ergo") == .needsPermission)
        #expect(ConnectionLine(hasPermission: true, isListening: false, mouseName: "MX Ergo") == .notListening)
        #expect(ConnectionLine(hasPermission: true, isListening: false, mouseName: nil) == .notListening)
        #expect(ConnectionLine(hasPermission: true, isListening: true, mouseName: nil) == .noMouse)
        #expect(ConnectionLine(hasPermission: true, isListening: true, mouseName: "MX Ergo") == .connected(name: "MX Ergo"))
    }
}

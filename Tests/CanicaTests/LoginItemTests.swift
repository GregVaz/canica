import Foundation
import Testing
@testable import Canica

@MainActor private final class FakeLoginService: LoginItemService {
    var status: LoginItemStatus
    var registerError: (any Error)?
    var registerCalls = 0
    var unregisterCalls = 0

    init(_ status: LoginItemStatus) { self.status = status }

    func register() throws {
        registerCalls += 1
        if let registerError { throw registerError }
        status = .enabled
    }

    func unregister() throws {
        unregisterCalls += 1
        status = .notRegistered
    }
}

private struct Refused: LocalizedError {
    var errorDescription: String? { "Operation not permitted" }
}

@MainActor @Suite struct LoginItemTests {
    @Test func startsWithTheStatusOfTheSystem() {
        #expect(LoginItemModel(service: FakeLoginService(.enabled)).isOn)
        #expect(!LoginItemModel(service: FakeLoginService(.notRegistered)).isOn)
    }

    @Test func turningItOnRegisters() {
        let service = FakeLoginService(.notRegistered)
        let model = LoginItemModel(service: service)
        model.setOn(true)
        #expect(service.registerCalls == 1)
        #expect(model.isOn)
        #expect(model.problem == nil)
    }

    @Test func turningItOffUnregisters() {
        let service = FakeLoginService(.enabled)
        let model = LoginItemModel(service: service)
        model.setOn(false)
        #expect(service.unregisterCalls == 1)
        #expect(!model.isOn)
    }

    @Test func aFailedRegistrationShowsWhyAndStaysOff() {
        let service = FakeLoginService(.notRegistered)
        service.registerError = Refused()
        let model = LoginItemModel(service: service)
        model.setOn(true)
        #expect(!model.isOn)
        #expect(model.problem == .failed(reason: "Operation not permitted"))
    }

    @Test func aLaterSuccessClearsTheProblem() {
        let service = FakeLoginService(.notRegistered)
        service.registerError = Refused()
        let model = LoginItemModel(service: service)
        model.setOn(true)
        service.registerError = nil
        model.setOn(true)
        #expect(model.problem == nil)
        #expect(model.isOn)
    }

    @Test func refreshReadsTheStatusAgain() {
        let service = FakeLoginService(.notRegistered)
        let model = LoginItemModel(service: service)
        service.status = .enabled
        model.refresh()
        #expect(model.isOn)
    }

    @Test func approvalPendingIsOnWithAProblemToExplain() {
        let model = LoginItemModel(service: FakeLoginService(.requiresApproval))
        #expect(model.isOn)
        #expect(model.problem == .needsApproval)
    }

    @Test func refreshKeepsTheLastFailureVisible() {
        let service = FakeLoginService(.notRegistered)
        service.registerError = Refused()
        let model = LoginItemModel(service: service)
        model.setOn(true)
        model.refresh()
        #expect(model.problem == .failed(reason: "Operation not permitted"))
    }

    @Test func aFailureGoesAwayWhenTheStatusLaterMatchesWhatWasAsked() {
        let service = FakeLoginService(.notRegistered)
        service.registerError = Refused()
        let model = LoginItemModel(service: service)
        model.setOn(true)
        // The user enables it in System Settings.
        service.status = .enabled
        model.refresh()
        #expect(model.isOn)
        #expect(model.problem == nil)
    }

    @Test func aFailureToTurnOffGoesAwayWhenItIsOffAfterAll() {
        let service = FakeLoginService(.enabled)
        let model = LoginItemModel(service: service)
        service.status = .enabled
        model.setOn(false)
        service.status = .notRegistered
        model.refresh()
        #expect(!model.isOn)
        #expect(model.problem == nil)
    }
}

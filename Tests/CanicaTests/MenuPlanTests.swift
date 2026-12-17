import Testing
@testable import Canica

@Suite struct MenuPlanTests {
    @Test func listsTheEntriesInOrder() {
        let plan = MenuPlan(connection: .connected(name: "MX Ergo"), isPaused: false, loginIsOn: false, loginProblem: nil)
        #expect(plan.entries == [
            .status(.connected(name: "MX Ergo")), .separator,
            .pause(isPaused: false), .openWindow, .openAtLogin(isOn: false), .separator,
            .quit,
        ])
    }

    @Test func offersResumeWhilePaused() {
        let plan = MenuPlan(connection: .noMouse, isPaused: true, loginIsOn: true, loginProblem: nil)
        #expect(plan.entries.contains(.pause(isPaused: true)))
        #expect(plan.entries.contains(.openAtLogin(isOn: true)))
    }

    @Test func aLoginProblemIsExplainedRightBelowTheToggle() {
        let plan = MenuPlan(connection: .needsPermission, isPaused: false, loginIsOn: false,
                            loginProblem: .failed(reason: "Not permitted"))
        let toggle = plan.entries.firstIndex(of: .openAtLogin(isOn: false))!
        #expect(plan.entries[toggle + 1] == .loginNote(.failed(reason: "Not permitted")))
    }

    @Test func approvalPendingIsExplainedToo() {
        let plan = MenuPlan(connection: .noMouse, isPaused: false, loginIsOn: true, loginProblem: .needsApproval)
        #expect(plan.entries.contains(.loginNote(.needsApproval)))
    }
}

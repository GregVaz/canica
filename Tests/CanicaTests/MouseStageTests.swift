import CanicaCore
import CoreGraphics
import Testing
@testable import Canica

@Suite @MainActor struct MouseStageTests {
    private let size = CGSize(width: 430, height: 380)

    private func screen(_ control: Control, camera: OrbitCamera = .start) -> CGPoint {
        camera.project(ErgoLayout.controlPoints[control]!.point.doubles, in: size)
    }

    @Test func clickingOnADotPicksItsControl() {
        for control in Control.allCases {
            let picked = MouseStage.control(at: screen(control), camera: .start, size: size, among: Control.allCases)
            #expect(picked == control, "\(control)")
        }
    }

    @Test func clickingAwayFromEveryControlPicksNothing() {
        #expect(MouseStage.control(at: CGPoint(x: 5, y: 5), camera: .start, size: size, among: Control.allCases) == nil)
    }

    @Test func theNearestControlWinsBetweenTwoClose() {
        let left = screen(.tiltLeft), right = screen(.tiltRight)
        let nearLeft = CGPoint(x: left.x + (right.x - left.x) * 0.2, y: left.y + (right.y - left.y) * 0.2)
        #expect(MouseStage.control(at: nearLeft, camera: .start, size: size, among: [.tiltLeft, .tiltRight]) == .tiltLeft)
    }

    @Test func onlyControlsOfTheMouseCanBePicked() {
        #expect(MouseStage.control(at: screen(.tiltRight), camera: .start, size: size, among: [.forward]) == nil)
    }

    @Test func pickingFollowsTheTurnedModel() {
        let turned = OrbitCamera(yaw: -1.0, pitch: 0.9)
        let there = screen(.wheelClick, camera: turned)
        #expect(MouseStage.control(at: there, camera: turned, size: size, among: Control.allCases) == .wheelClick)
    }

    @Test func aControlFacingTheCameraIsFullyVisibleAndOneFacingAwayIsFaint() throws {
        let anchor = try #require(ErgoLayout.controlPoints[.wheelClick])
        let top = OrbitCamera(yaw: 0, pitch: 1.4)
        #expect(MouseStage.visibility(of: anchor, camera: top) > 0.95)
        let below = OrbitCamera(yaw: .pi, pitch: 0.1)
        #expect(MouseStage.visibility(of: anchor, camera: below) < 0.6)
        let away = (point: anchor.point, normal: -anchor.normal)
        #expect(MouseStage.visibility(of: away, camera: top) == 0.25)
    }

    @Test func everyControlIsVisibleInTheDefaultView() {
        for control in Control.allCases {
            let anchor = ErgoLayout.controlPoints[control]!
            #expect(MouseStage.visibility(of: anchor, camera: .start) > 0.7, "\(control)")
        }
    }

    @Test func theDefaultViewKeepsEveryDotInsideTheStage() {
        for control in Control.allCases {
            let point = screen(control)
            #expect(CGRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20).contains(point), "\(control)")
        }
    }
}

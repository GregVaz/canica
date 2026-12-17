import CanicaCore
import CoreGraphics
import simd
import Testing
@testable import Canica

@Suite @MainActor struct MouseStageTests {
    private let size = CGSize(width: 430, height: 380)
    private static let scene = ErgoGeometry.makeScene()!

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

    @Test func aControlFacingTheCameraIsFullyVisibleAndOneFacingAwayIsHidden() throws {
        let anchor = try #require(ErgoLayout.controlPoints[.wheelClick])
        let top = OrbitCamera(yaw: 0, pitch: 1.4)
        #expect(MouseStage.visibility(of: anchor, camera: top, heights: nil) > 0.95)
        let away = (point: anchor.point, normal: -anchor.normal)
        #expect(MouseStage.visibility(of: away, camera: top, heights: nil) == 0)
    }

    @Test func everyControlIsVisibleInTheDefaultView() {
        for control in Control.allCases {
            let anchor = ErgoLayout.controlPoints[control]!
            #expect(MouseStage.visibility(of: anchor, camera: .start, heights: Self.scene.heights[control]) > 0.7, "\(control)")
        }
    }

    @Test func aControlThatFacesAwayOrIsBehindTheBodyIsNeitherShownNorPicked() {
        // From the front and low the wheel's dot faces away; from the right, the buttons on the left wall are behind the body.
        let behind = OrbitCamera(yaw: .pi, pitch: 0.1), right = OrbitCamera(yaw: -1.4, pitch: 0.12)
        for (control, camera) in [(Control.wheelClick, behind), (.forward, right), (.back, right)] {
            let anchor = ErgoLayout.controlPoints[control]!
            #expect(MouseStage.visibility(of: anchor, camera: camera, heights: Self.scene.heights[control]) < 0.05, "\(control) from \(camera)")
            let there = camera.project(anchor.point.doubles, in: size)
            #expect(MouseStage.control(at: there, camera: camera, size: size, among: Control.allCases, heights: Self.scene.heights) != control)
        }
    }

    /// Whether the line from the eye to a point crosses the mesh before it gets there (Moller-Trumbore).
    private func isHiddenByTheMesh(_ point: Vec3, from eye: Vec3, ignoring own: Set<UInt8>) -> Bool {
        let mesh = Self.scene.mesh
        let direction = simd_normalize(point - eye), reach = simd_length(point - eye) - 1.5
        for triangle in 0..<mesh.triangleCount where mesh.materials[triangle] != ErgoMaterials.desk && !own.contains(mesh.materials[triangle]) {
            let a = mesh.positions[Int(mesh.indices[triangle * 3])], b = mesh.positions[Int(mesh.indices[triangle * 3 + 1])]
            let c = mesh.positions[Int(mesh.indices[triangle * 3 + 2])]
            let edge1 = b - a, edge2 = c - a, p = simd_cross(direction, edge2), determinant = simd_dot(edge1, p)
            if abs(determinant) < 1e-9 { continue }
            let toEye = eye - a, u = simd_dot(toEye, p) / determinant
            if u < 0 || u > 1 { continue }
            let q = simd_cross(toEye, edge1), v = simd_dot(direction, q) / determinant
            if v < 0 || u + v > 1 { continue }
            let t = simd_dot(edge2, q) / determinant
            if t > 0, t < reach { return true }
        }
        return false
    }

    @Test func theCheapVisibilityCheckAgreesWithTheMeshWhereTheControlFacesTheCamera() {
        var checked = 0
        // Views from every side, low and high, among them some where the wheel or a tab does stand in the way.
        let views: [(yaw: Double, pitch: Double)] = [(-1.4, 0.4), (0, 0.1), (0.5, 0.1), (1, 0.1), (-2.5, 0.1), (1.5, 0.95), (2.5, 0.4),
                                                     (3, 0.1), (0.4, 0.95), (-1, 0.4), (2, 0.95), (3, 1.45), (-0.5, 1.45)]
        for (yaw, pitch) in views {
            do {
                let camera = OrbitCamera(yaw: yaw, pitch: pitch)
                let eye = camera.eye.floats
                for control in Control.allCases {
                    let anchor = ErgoLayout.controlPoints[control]!
                    guard camera.facing(normal: anchor.normal.doubles, at: anchor.point.doubles) > 0.3 else { continue }
                    let seen = MouseStage.visibility(of: anchor, camera: camera, heights: Self.scene.heights[control]) > 0.5
                    #expect(seen == !isHiddenByTheMesh(anchor.point, from: eye, ignoring: Set(control.litParts.map(\.materialIndex))), "\(control) from yaw \(yaw) pitch \(pitch)")
                    checked += 1
                }
            }
        }
        #expect(checked > 15)
    }

    @Test func theDefaultViewKeepsEveryDotInsideTheStage() {
        for control in Control.allCases {
            let point = screen(control)
            #expect(CGRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20).contains(point), "\(control)")
        }
    }
}

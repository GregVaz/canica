import CoreGraphics
import Testing
@testable import CanicaCore

@Suite struct OrbitCameraProjectionTests {
    private let size = CGSize(width: 400, height: 350)

    @Test func theTargetIsInTheMiddleOfTheView() {
        for camera in [OrbitCamera.start, OrbitCamera(yaw: -2, pitch: 1.2), OrbitCamera(yaw: 3, pitch: 0.1)] {
            let point = camera.project(OrbitCamera.target, in: size)
            #expect(abs(point.x - 200) < 1e-6 && abs(point.y - 175) < 1e-6)
        }
    }

    @Test func aMillimetreOnTheTargetPlaneIsTheDocumentedNumberOfPixels() {
        let camera = OrbitCamera(yaw: 0, pitch: 0.5)
        let right = camera.basis.right
        let moved = camera.project(OrbitCamera.target + right * 10, in: size)
        let pixels = OrbitCamera.pixelsPerMillimetre(in: size)
        #expect(abs(pixels - min(400.0 / Double(OrbitCamera.fitSize.width), 350.0 / Double(OrbitCamera.fitSize.height))) < 1e-9)
        #expect(abs((moved.x - 200) - 10 * pixels) < 1e-6)
        #expect(abs(moved.y - 175) < 1e-6)
    }

    @Test func rightAndUpOfTheModelAreRightAndUpOnScreenFromBehind() {
        let camera = OrbitCamera(yaw: 0, pitch: 0.3)
        let centre = camera.project(OrbitCamera.target, in: size)
        #expect(camera.project(OrbitCamera.target + SIMD3(20, 0, 0), in: size).x > centre.x)
        #expect(camera.project(OrbitCamera.target + SIMD3(0, 20, 0), in: size).y < centre.y)
    }

    @Test func positiveYawPutsTheCameraOnTheLeftOfTheMouse() {
        #expect(OrbitCamera(yaw: 0.5, pitch: 0.5).eye.x < OrbitCamera.target.x)
        #expect(OrbitCamera(yaw: -0.5, pitch: 0.5).eye.x > OrbitCamera.target.x)
        #expect(OrbitCamera(yaw: 0, pitch: 0.5).eye.z > OrbitCamera.target.z)
    }

    @Test func draggingRightPushesTheNearSideToTheRight() {
        let near = OrbitCamera.target + SIMD3(0, 0, 50)
        var camera = OrbitCamera(yaw: 0, pitch: 0.6)
        let before = camera.project(near, in: size).x
        camera.drag(dx: 40, dy: 0)
        #expect(camera.project(near, in: size).x > before)
    }

    @Test func draggingDownShowsMoreOfTheTop() {
        var camera = OrbitCamera(yaw: 0, pitch: 0.6)
        let before = camera.eye.y
        camera.drag(dx: 0, dy: 40)
        #expect(camera.eye.y > before)
    }

    @Test func nearerPointsAppearLarger() {
        let camera = OrbitCamera(yaw: 0, pitch: 0)
        let centre = camera.project(OrbitCamera.target, in: size)
        let farOffset = camera.project(OrbitCamera.target + SIMD3(20, 0, -100), in: size).x - centre.x
        let nearOffset = camera.project(OrbitCamera.target + SIMD3(20, 0, 100), in: size).x - centre.x
        #expect(nearOffset > farOffset)
    }

    @Test func aSurfaceFacingAwayHasNegativeFacing() {
        let camera = OrbitCamera(yaw: 0, pitch: 0.5)
        let point = OrbitCamera.target
        #expect(camera.facing(normal: SIMD3(0, 0, 1), at: point) > 0)
        #expect(camera.facing(normal: SIMD3(0, 0, -1), at: point) < 0)
        #expect(abs(camera.facing(normal: SIMD3(0, 1, 0), at: point) - sin(0.5)) < 1e-9)
    }

    @Test func turningToTheStartTakesTheShortWayRound() {
        let far = OrbitCamera(yaw: OrbitCamera.start.yaw + 2 * .pi - 0.2, pitch: 1.2)
        let halfway = far.turning(to: .start, progress: 0.5)
        #expect(abs(halfway.yaw - (far.yaw + 0.1)) < 1e-9)
        #expect(abs(halfway.pitch - (1.2 + OrbitCamera.start.pitch) / 2) < 1e-9)
        #expect(far.turning(to: .start, progress: 0).yaw == far.yaw)
        let end = far.turning(to: .start, progress: 1)
        #expect(abs(end.yaw - (far.yaw + 0.2)) < 1e-9 && end.pitch == OrbitCamera.start.pitch)
    }

    @Test func theFieldOfViewMatchesTheScale() {
        let fov = OrbitCamera.verticalFieldOfView(in: size)
        let reach = tan(fov / 2) * OrbitCamera.distance
        #expect(abs(reach * OrbitCamera.pixelsPerMillimetre(in: size) - 175) < 1e-6)
    }
}

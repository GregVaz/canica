import Testing
@testable import CanicaCore

@Suite struct OrbitCameraTests {
    @Test func startIsInsideThePitchLimits() {
        #expect((0.1...1.45).contains(OrbitCamera.start.pitch))
    }

    @Test func dragRotatesEightThousandthsOfARadianPerPoint() {
        var camera = OrbitCamera.start
        let start = camera
        camera.drag(dx: 50, dy: 0)
        #expect(abs(camera.yaw - (start.yaw + 0.4)) < 1e-9)
        #expect(camera.pitch == start.pitch)
    }

    @Test func dragChangesPitchByTheSameRate() {
        var camera = OrbitCamera(yaw: 0, pitch: 0.5)
        camera.drag(dx: 0, dy: 25)
        #expect(abs(camera.pitch - 0.7) < 1e-9)
    }

    @Test func pitchIsClampedToTheUpperLimit() {
        var camera = OrbitCamera.start
        camera.drag(dx: 0, dy: 100_000)
        #expect(camera.pitch == 1.45)
    }

    @Test func pitchIsClampedToTheLowerLimit() {
        var camera = OrbitCamera.start
        camera.drag(dx: 0, dy: -100_000)
        #expect(camera.pitch == 0.1)
    }

    @Test func yawIsNotLimited() {
        var camera = OrbitCamera.start
        camera.drag(dx: 10_000, dy: 0)
        #expect(camera.yaw > 70)
    }
}

import AppKit
import CanicaCore
import Metal
import simd
import Testing
@testable import Canica

/// These draw with RealityKit and Metal. Where there is no GPU (some virtual machines), they are
/// skipped, never passed silently.
@Suite(.serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a Metal device")) @MainActor struct MouseRendererTests {
    private static let accent = CGColor(srgbRed: 0.04, green: 0.56, blue: 0.42, alpha: 1)

    private func renderer() async throws -> MouseRenderer {
        // Nothing else in the scene: the markers must not be hidden behind the model.
        let meshes: [ErgoPart: MeshData] = [.greenLight: Sphere.mesh(center: Vec3(0, -50, 0), radius: 1, columns: 8, rows: 4)]
        do {
            return try await MouseRenderer.make(meshes: meshes, appearance: .light, accent: Self.accent)
        } catch {
            try Test.cancel("RealityKit cannot render here: \(error)")
        }
    }

    private func request(_ camera: OrbitCamera, size: CGSize = CGSize(width: 400, height: 350), markers: [Vec3] = [],
                         lit: Set<Control> = []) -> RenderRequest {
        RenderRequest(camera: camera, width: Int(size.width), height: Int(size.height), lit: lit, selected: nil, appearance: .light,
                      accent: Self.accent, markers: markers)
    }

    /// Centre of the magenta marker pixels, or nil if none.
    private func markerCentre(in image: CGImage) -> CGPoint? {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var sumX = 0.0, sumY = 0.0, count = 0.0
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                if pixels[i] > 150, pixels[i + 1] < 110, pixels[i + 2] > 150 {
                    sumX += Double(x) + 0.5
                    sumY += Double(y) + 0.5
                    count += 1
                }
            }
        }
        return count > 3 ? CGPoint(x: sumX / count, y: sumY / count) : nil
    }

    @Test func aMarkerAppearsWhereTheCameraProjectsItsPoint() async throws {
        let renderer = try await renderer()
        let cameras = [OrbitCamera.start, OrbitCamera(yaw: -1.2, pitch: 0.4), OrbitCamera(yaw: 2.5, pitch: 1.2),
                       OrbitCamera(yaw: 0, pitch: 0.1)]
        let sizes = [CGSize(width: 400, height: 350), CGSize(width: 520, height: 300)]
        for camera in cameras {
            for size in sizes {
                for control in Control.allCases {
                    let point = try #require(ErgoLayout.controlPoints[control]).point
                    let image = try #require(await renderer.render(request(camera, size: size, markers: [point])))
                    let found = try #require(markerCentre(in: image), "\(control) not visible from \(camera)")
                    let expected = camera.project(SIMD3(Double(point.x), Double(point.y), Double(point.z)), in: size)
                    #expect(abs(found.x - expected.x) <= 2 && abs(found.y - expected.y) <= 2,
                            "\(control) \(camera) \(size): drawn at \(found), projected to \(expected)")
                }
            }
        }
    }

    @Test func theSamePictureComesFromTheSameRequest() async throws {
        let renderer = try await renderer()
        let first = try #require(await renderer.render(request(.start)))
        let second = try #require(await renderer.render(request(.start)))
        #expect(first.dataProvider?.data == second.dataProvider?.data)
    }

    @Test func theBackgroundIsTransparent() async throws {
        let renderer = try await renderer()
        let image = try #require(await renderer.render(request(.start)))
        #expect(image.alphaInfo == .premultipliedFirst)
        let data = try #require(image.dataProvider?.data) as Data
        #expect(data[3] == 0, "the corner has no alpha")
    }

    // MARK: The host

    private func waitForPicture(_ host: MouseModelHost, differentFrom old: CGImage?) async -> CGImage? {
        for _ in 0..<12000 {
            if let image = host.image, old == nil || image.dataProvider?.data != old?.dataProvider?.data { return image }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }

    @Test func theHostDrawsTheRealModelLightsAControlAndForgetsEverythingOnRelease() async throws {
        let host = MouseModelHost.shared
        host.wake()
        let rest = request(.start, size: CGSize(width: 300, height: 260))
        host.request(rest)
        let unlit = try #require(await waitForPicture(host, differentFrom: nil), "unavailable: \(host.isUnavailable), active: \(host.isActive)")
        #expect(unlit.width == 300 && unlit.height == 260)

        var lit = rest
        lit.lit = [.back]
        host.request(lit)
        let glowing = try #require(await waitForPicture(host, differentFrom: unlit))
        #expect(glowing.dataProvider?.data != unlit.dataProvider?.data)

        host.release()
        #expect(host.image == nil && !host.isActive)
        host.request(rest)
        try await Task.sleep(for: .milliseconds(200))
        #expect(host.image == nil, "a closed window asks for nothing")
    }

    @Test func aPictureFromBeforeTheWindowClosedNeverShowsAfterItOpensAgain() async throws {
        let host = MouseModelHost.shared
        host.wake()
        host.request(request(.start, size: CGSize(width: 200, height: 180), lit: [.wheelClick]))
        host.release()
        host.wake()
        try await Task.sleep(for: .milliseconds(1500))
        #expect(host.image == nil, "nothing was asked for after reopening, so nothing may appear")
        host.release()
    }
}

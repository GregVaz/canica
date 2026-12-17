import AppKit
import CanicaCore
import simd
import Testing
@testable import Canica

/// The renderer draws on the CPU, so these run wherever the tests do.
@Suite(.serialized) @MainActor struct MouseRendererTests {
    private static let accent = CGColor(srgbRed: 0.04, green: 0.56, blue: 0.42, alpha: 1)

    private func renderer() -> MouseRenderer {
        // Nothing else in the scene: the markers must not be hidden behind the model.
        MouseRenderer.make(meshes: [.greenLight: Sphere.mesh(center: Vec3(0, -50, 0), radius: 1, columns: 8, rows: 4)])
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
        let renderer = renderer()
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
        let renderer = renderer()
        let first = try #require(await renderer.render(request(.start)))
        let second = try #require(await renderer.render(request(.start)))
        #expect(first.dataProvider?.data == second.dataProvider?.data)
    }

    @Test func theBackgroundIsTransparent() async throws {
        let renderer = renderer()
        let image = try #require(await renderer.render(request(.start)))
        #expect(image.alphaInfo == .premultipliedFirst)
        let data = try #require(image.dataProvider?.data) as Data
        #expect(data[3] == 0, "the corner has no alpha")
    }

    private func bytes(_ image: CGImage) throws -> [UInt8] {
        Array(try #require(image.dataProvider?.data) as Data)
    }

    @Test func everyPixelIsAValidPremultipliedColourInBothAppearances() async throws {
        let renderer = renderer()
        for appearance in [ModelAppearance.light, .dark] {
            var asked = request(OrbitCamera(yaw: 0.6, pitch: 0.8), markers: [Vec3(0, 0, 60)])
            asked.appearance = appearance
            let pixels = try bytes(try #require(await renderer.render(asked)))
            var partial = 0
            for index in stride(from: 0, to: pixels.count, by: 4) {
                let alpha = pixels[index + 3]
                #expect(pixels[index] <= alpha && pixels[index + 1] <= alpha && pixels[index + 2] <= alpha, "\(appearance) pixel \(index / 4)")
                if alpha > 0 && alpha < 255 { partial += 1 }
            }
            #expect(partial > 50, "edges and the shadow have partial alpha")
        }
    }

    @Test func theShadowOnTheDeskIsFaintAndHasNoColour() async throws {
        let renderer = renderer()
        let pixels = try bytes(try #require(await renderer.render(request(OrbitCamera(yaw: 0.4, pitch: 1.0)))))
        var strongest = 0
        for index in stride(from: 0, to: pixels.count, by: 4) where pixels[index + 3] > 0 {
            #expect(pixels[index] == 0 && pixels[index + 1] == 0 && pixels[index + 2] == 0, "a shadow is black")
            strongest = max(strongest, Int(pixels[index + 3]))
        }
        #expect(strongest > 20 && strongest < 130, "subtle, not a dark patch: \(strongest)")
    }

    @Test func aDraftOfALargeWindowHasFewerPixelsButTheSameShape() async throws {
        let renderer = renderer()
        var large = request(.start, size: CGSize(width: 2400, height: 1800))
        let final = try #require(await renderer.render(large))
        #expect(final.width == 2400 && final.height == 1800)
        large.isDraft = true
        let draft = try #require(await renderer.render(large))
        #expect(draft.width * draft.height <= MouseRenderer.draftPixelBudget + draft.width + draft.height)
        #expect(abs(Double(draft.width) / Double(draft.height) - 4.0 / 3.0) < 0.01)
        var small = request(.start)
        small.isDraft = true
        #expect(try #require(await renderer.render(small)).width == 400, "a small window needs no draft")
    }

    @Test func theSamplesPerPixelFallAsThePictureGrows() {
        #expect(MouseRenderer.samples(forPixels: 1_040_000, isDraft: false) == 3)
        #expect(MouseRenderer.samples(forPixels: 4_184 * 2_580, isDraft: false) == 2)
        #expect(MouseRenderer.samples(forPixels: 7_000 * 4_300, isDraft: false) == 1)
        #expect(MouseRenderer.samples(forPixels: 1_000, isDraft: true) == 2)
        for pixels in [500_000, 2_000_000, 5_000_000, 12_000_000, 40_000_000] {
            let samples = MouseRenderer.samples(forPixels: pixels, isDraft: false)
            #expect(pixels * samples * samples <= 48_000_000 || samples == 1, "\(pixels)")
        }
    }

    @Test func releasingTheMemoryOfTheRendererDoesNotChangeTheNextPicture() async throws {
        let renderer = renderer()
        let before = try bytes(try #require(await renderer.render(request(.start))))
        renderer.releaseTexture()
        #expect(try bytes(try #require(await renderer.render(request(.start)))) == before)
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
        let unlit = try #require(await waitForPicture(host, differentFrom: nil), "active: \(host.isActive)")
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

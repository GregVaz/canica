import AppKit
import CanicaCore
import simd
import Testing
@testable import Canica

/// The renderer draws on the CPU, so these run wherever the tests do.
@Suite(.serialized) @MainActor struct MouseRendererTests {
    private static let accent = CGColor(srgbRed: 0.04, green: 0.56, blue: 0.42, alpha: 1)

    /// The desk and, if given, a marker sphere at each point: nothing else in the scene, so that no marker is hidden by the model.
    private func renderer(markers: [Vec3] = []) -> MouseRenderer {
        let marker = ErgoPart.greenLight.materialIndex
        let points = markers.isEmpty ? [Vec3(0, -50, 0)] : markers
        let parts = points.map { TriangleMesh.Part(Sphere.mesh(center: $0, radius: markers.isEmpty ? 1 : 2, columns: 16, rows: 8), material: marker) }
        return MouseRenderer.make(scene: ModelScene(mesh: TriangleMesh(parts: parts + [ErgoGeometry.desk()]), seams: nil))
    }

    private func request(_ camera: OrbitCamera, size: CGSize = CGSize(width: 400, height: 350)) -> RenderRequest {
        RenderRequest(camera: camera, width: Int(size.width), height: Int(size.height), lit: [], selected: nil, appearance: .light,
                      accent: Self.accent)
    }

    /// Centre of the pixels with the colour of the marker (the light of the green indicator), or nil if none.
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
                if pixels[i + 1] > 225, pixels[i] < 80, pixels[i + 2] > 90, pixels[i + 2] < 140 {
                    sumX += Double(x) + 0.5
                    sumY += Double(y) + 0.5
                    count += 1
                }
            }
        }
        return count > 3 ? CGPoint(x: sumX / count, y: sumY / count) : nil
    }

    @Test func aMarkerAppearsWhereTheCameraProjectsItsPoint() async throws {
        let cameras = [OrbitCamera.start, OrbitCamera(yaw: -1.2, pitch: 0.4), OrbitCamera(yaw: 2.5, pitch: 1.2),
                       OrbitCamera(yaw: 0, pitch: 0.1)]
        let sizes = [CGSize(width: 400, height: 350), CGSize(width: 520, height: 300)]
        for camera in cameras {
            for size in sizes {
                for control in Control.allCases {
                    let point = try #require(ErgoLayout.controlPoints[control]).point
                    let image = try #require(await renderer(markers: [point]).render(request(camera, size: size)))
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
        for appearance in [ModelAppearance.light, .dark] {
            var asked = request(OrbitCamera(yaw: 0.6, pitch: 0.8))
            asked.appearance = appearance
            let pixels = try bytes(try #require(await renderer(markers: [Vec3(0, 0, 60)]).render(asked)))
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

    @Test func theShadowFadesToNothingBeforeTheEdgeOfThePicture() async throws {
        let renderer = renderer()
        // The stage of the window at 900x620 and at 760x540, in pixels at 2x.
        for size in [CGSize(width: 860, height: 954), CGSize(width: 584, height: 680)] {
            for camera in [OrbitCamera.start, OrbitCamera(yaw: -1.2, pitch: 0.4), OrbitCamera(yaw: 2.5, pitch: 1.2)] {
                let image = try #require(await renderer.render(request(camera, size: size)))
                let pixels = try bytes(image)
                let width = image.width, height = image.height
                var strongest = 0
                for x in 0..<width { strongest = max(strongest, Int(pixels[x * 4 + 3]), Int(pixels[((height - 1) * width + x) * 4 + 3])) }
                for y in 0..<height { strongest = max(strongest, Int(pixels[y * width * 4 + 3]), Int(pixels[(y * width + width - 1) * 4 + 3])) }
                #expect(strongest == 0, "\(camera) \(size): alpha \(strongest) at the border")
            }
        }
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
}

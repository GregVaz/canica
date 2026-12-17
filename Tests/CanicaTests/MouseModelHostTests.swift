import AppKit
import CanicaCore
import CoreGraphics
import Synchronization
import Testing
@testable import Canica

/// The host with a stand-in for the geometry and for the renderer, so that the tests decide when each one finishes.
@Suite(.serialized) @MainActor struct MouseModelHostTests {
    private static let accent = CGColor(srgbRed: 0.04, green: 0.56, blue: 0.42, alpha: 1)

    /// A geometry that waits at a gate. The nth generation gives a scene of n triangles.
    private final class FakeGeometry: Sendable {
        private struct State { var started = 0, running = 0, peak = 0 }
        private let state = Mutex(State())
        let gate = Gate()
        let honoursCancellation: Bool

        init(honoursCancellation: Bool = true) { self.honoursCancellation = honoursCancellation }

        var started: Int { state.withLock { $0.started } }
        var peak: Int { state.withLock { $0.peak } }

        var generate: MouseModelHost.Generate {
            { [self] isCancelled in
                let number = state.withLock { state -> Int in
                    state.started += 1
                    state.running += 1
                    state.peak = max(state.peak, state.running)
                    return state.started
                }
                await gate.wait()
                state.withLock { $0.running -= 1 }
                if honoursCancellation, isCancelled() { return nil }
                return ModelScene(mesh: Self.mesh(triangles: number), seams: nil)
            }
        }

        private static func mesh(triangles: Int) -> TriangleMesh {
            TriangleMesh(positions: [Vec3](repeating: .zero, count: 3), normals: [Vec3](repeating: Vec3(0, 1, 0), count: 3),
                         indices: Array((0..<triangles).flatMap { _ in [UInt32(0), 1, 2] }), materials: [UInt8](repeating: 0, count: triangles))
        }
    }

    /// A renderer that records its requests and answers with a picture as wide as the scene had triangles.
    private final class FakeMaker: PictureMaker {
        let width: Int
        let gate: Gate?
        var requests: [RenderRequest] = []
        var released = 0

        init(width: Int, gate: Gate? = nil) {
            self.width = width
            self.gate = gate
        }

        func render(_ request: RenderRequest) async -> CGImage? {
            requests.append(request)
            await gate?.wait()
            return FrameBuffer(width: width, height: 1)?.makeImage()
        }

        func releaseTexture() { released += 1 }
    }

    private func request(_ lit: Set<Control> = [], draft: Bool = false) -> RenderRequest {
        RenderRequest(camera: .start, width: 100, height: 80, lit: lit, selected: nil, appearance: .light, accent: Self.accent, isDraft: draft)
    }

    /// A host that makes its geometry with `geometry` and draws with the makers it keeps in `makers`.
    private func host(_ geometry: FakeGeometry, makers: Box<[FakeMaker]>, drawGate: Gate? = nil) -> MouseModelHost {
        MouseModelHost(generate: geometry.generate) { scene in
            let maker = FakeMaker(width: scene.mesh.triangleCount, gate: drawGate)
            makers.value.append(maker)
            return maker
        }
    }

    private final class Box<T> {
        var value: T
        init(_ value: T) { self.value = value }
    }

    private func letTheHostRun(until done: () -> Bool) async {
        for _ in 0..<10_000 where !done() { await Task.yield() }
    }

    @Test func theHostDrawsTheNewestRequestAndForgetsEverythingOnRelease() async throws {
        let geometry = FakeGeometry(), makers = Box<[FakeMaker]>([])
        geometry.gate.open()
        let host = host(geometry, makers: makers)
        host.wake()
        host.request(request())
        host.request(request([.back]))
        await host.drawing?.value
        let maker = try #require(makers.value.first)
        #expect(host.image?.width == 1)
        #expect(maker.requests.last?.lit == [.back], "the newest request is the one that is drawn")

        host.release()
        #expect(host.image == nil && !host.isActive && maker.released == 1)
        let before = maker.requests.count
        host.request(request())
        #expect(host.drawing?.isCancelled != nil)
        await host.drawing?.value
        #expect(maker.requests.count == before && host.image == nil, "a closed window asks for nothing")
    }

    @Test func aPictureThatWasBeingDrawnWhenTheWindowClosedNeverShowsAfterItOpensAgain() async throws {
        let geometry = FakeGeometry(), makers = Box<[FakeMaker]>([]), drawGate = Gate()
        geometry.gate.open()
        let host = host(geometry, makers: makers, drawGate: drawGate)
        host.wake()
        host.request(request())
        await letTheHostRun { makers.value.first?.requests.count == 1 }
        let old = try #require(host.drawing)

        host.release()
        host.wake()
        drawGate.open()
        await old.value
        #expect(host.image == nil, "the picture belongs to the window that closed")
        host.request(request())
        await host.drawing?.value
        #expect(host.image != nil, "and the new window draws its own")
        host.release()
    }

    @Test func openingAgainWhileTheFirstGeometryIsStillBeingMadeNeverRunsTwoAtOnce() async throws {
        let geometry = FakeGeometry(), makers = Box<[FakeMaker]>([])
        let host = host(geometry, makers: makers)
        host.wake()
        await letTheHostRun { geometry.started == 1 }
        host.release()
        host.wake()
        for _ in 0..<50 { await Task.yield() }
        #expect(geometry.started == 1, "the second generation waits for the first to end")
        geometry.gate.open()
        host.request(request())
        await host.drawing?.value
        #expect(geometry.peak == 1)
        #expect(makers.value.count == 1 && host.image?.width == 2, "only the newer geometry makes a renderer")
        host.release()
    }

    @Test func anOlderGenerationThatIgnoresTheCancellationNeverReplacesTheNewerOne() async throws {
        let geometry = FakeGeometry(honoursCancellation: false), makers = Box<[FakeMaker]>([])
        let host = host(geometry, makers: makers)
        host.wake()
        await letTheHostRun { geometry.started == 1 }
        host.release()
        host.wake()
        geometry.gate.open()
        host.request(request())
        await host.drawing?.value
        #expect(makers.value.count == 1 && host.image?.width == 2, "pictures: \(makers.value.map(\.width))")
        host.release()
    }

    @Test func aWindowThatIsHiddenDrawsNothingAndDrawsTheNewestRequestOnceWhenItComesBack() async throws {
        let geometry = FakeGeometry(), makers = Box<[FakeMaker]>([])
        geometry.gate.open()
        let host = host(geometry, makers: makers)
        host.wake()
        host.request(request())
        await host.drawing?.value
        let maker = try #require(makers.value.first)
        let drawn = maker.requests.count

        host.setVisible(false)
        host.request(request([.back]))
        host.request(request([.forward]))
        host.request(request([.wheelClick]))
        await host.drawing?.value
        for _ in 0..<20 { await Task.yield() }
        #expect(maker.requests.count == drawn, "nothing is drawn while it is hidden")

        host.setVisible(true)
        await host.drawing?.value
        #expect(maker.requests.count == drawn + 1 && maker.requests.last?.lit == [.wheelClick])
        host.release()
    }

    @Test func showingAWindowThatIsAlreadyOpenDoesNotAskForANewPicture() async throws {
        let geometry = FakeGeometry(), makers = Box<[FakeMaker]>([])
        geometry.gate.open()
        let host = host(geometry, makers: makers)
        host.wake()
        let epoch = host.epoch
        await letTheHostRun { geometry.started == 1 }
        host.wake()
        for _ in 0..<50 { await Task.yield() }
        #expect(host.epoch == epoch && geometry.started == 1)
        host.release()
        host.wake()
        #expect(host.epoch == epoch + 1, "a window that was closed and opens again does")
        host.release()
    }

    @Test func theRealRendererDrawsThroughTheHost() async throws {
        let host = MouseModelHost()
        host.wake()
        host.request(RenderRequest(camera: .start, width: 300, height: 260, lit: [], selected: nil, appearance: .light, accent: Self.accent))
        await host.drawing?.value
        let picture = try #require(host.image)
        #expect(picture.width == 300 && picture.height == 260)
        host.release()
        #expect(host.image == nil)
    }
}

@Suite @MainActor struct WindowVisibilityTests {
    @Test func aMinimizedOrCoveredWindowIsNotSeen() {
        #expect(AppController.isSeen(miniaturized: false, occlusion: [.visible]))
        #expect(!AppController.isSeen(miniaturized: true, occlusion: [.visible]))
        #expect(!AppController.isSeen(miniaturized: false, occlusion: []))
    }
}

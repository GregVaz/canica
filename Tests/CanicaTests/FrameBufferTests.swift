import Foundation
import Testing
@testable import Canica

@Suite struct FrameBufferTests {
    @Test func pageMemoryStartsEmptyAndKeepsItsValues() throws {
        let memory = try #require(PageMemory(bytes: 10_000))
        let values = memory.slab(of: UInt32.self, count: 2500)
        #expect(values.allSatisfy { $0 == 0 })
        values[2499] = 7
        #expect(values[2499] == 7 && memory.byteCount % 4096 == 0 || memory.byteCount % 16384 == 0)
    }

    @Test func aSlabCopiesItsInputAndKeepsItsMemoryAlive() {
        var slab: Slab<Float>? = Slab(copying: [1, 2, 3, 4])
        #expect(Array(slab!) == [1, 2, 3, 4])
        let other = Slab<Float>(count: 6)
        other.copy(slab!, to: 1)
        slab = nil
        #expect(Array(other) == [0, 1, 2, 3, 4, 0])
    }

    @Test func parallelMapKeepsTheOrder() {
        let values = Parallel.map(count: 10_000, chunk: 97) { $0 * 2 }
        #expect(values.count == 10_000 && values.enumerated().allSatisfy { $0.element == $0.offset * 2 })
    }

    @Test func scratchMemoryIsReusedAndReleasedOnRequest() throws {
        let pool = ScratchPool()
        let first = try #require(pool.borrow(bytes: 50_000))
        let address = first.base
        pool.giveBack(first)
        #expect(pool.borrow(bytes: 40_000)?.base == address, "a free piece that is big enough is reused")
        pool.release()
        #expect(pool.borrow(bytes: 1000) != nil)
    }

    @Test func joiningMeshesRebasesTheIndicesAndFillsMissingOcclusion() {
        let a = TriangleMesh(positions: [Vec3(0, 0, 0), Vec3(1, 0, 0), Vec3(0, 1, 0)], normals: [Vec3](repeating: Vec3(0, 0, 1), count: 3),
                             indices: [0, 1, 2], materials: [3])
        let b = TriangleMesh(positions: [Vec3(0, 0, 1), Vec3(1, 0, 1), Vec3(0, 1, 1)], normals: [Vec3](repeating: Vec3(0, 0, 1), count: 3),
                             occlusion: [0.5, 0.5, 0.5], indices: [0, 2, 1], materials: [5])
        let joined = TriangleMesh(joining: [a, b])
        #expect(Array(joined.indices) == [0, 1, 2, 3, 5, 4])
        #expect(Array(joined.materials) == [3, 5])
        #expect(Array(joined.occlusion) == [1, 1, 1, 0.5, 0.5, 0.5])
        #expect(joined.triangleCount == 2)
    }

    @Test func scratchMemoryThatNoLongerFitsIsFreedWhenThePictureEnds() throws {
        let pool = ScratchPool()
        for step in 1...30 {
            let piece = try #require(pool.borrow(bytes: step * 100_000))
            pool.giveBack(piece)
            pool.finishPicture()
        }
        #expect(pool.idleBytes <= 3_100_000 + 16_384, "only the last piece is kept: \(pool.idleBytes) bytes")
    }

    @Test func theIdlePiecesAreBoundedByTheNumberOfWorkers() throws {
        let pool = ScratchPool()
        let pieces = try (0..<200).map { _ in try #require(pool.borrow(bytes: 20_000)) }
        for piece in pieces { pool.giveBack(piece) }
        pool.finishPicture()
        #expect(pool.idleCount <= ProcessInfo.processInfo.activeProcessorCount + 4, "\(pool.idleCount) pieces")
    }

    @Test func aGrowingPictureDoesNotPileUpScratchMemoryInTheRasterizer() throws {
        let mesh = TriangleMesh(positions: [Vec3(-1, -1, 5), Vec3(1, -1, 5), Vec3(0, 1, 5)], normals: [Vec3](repeating: Vec3(0, 0, -1), count: 3),
                                indices: [0, 2, 1], materials: [0])
        func draw(_ rasterizer: Rasterizer, width: Int, height: Int) throws {
            let frame = try #require(FrameBuffer(width: width, height: height))
            let camera = Projection(eye: .zero, right: Vec3(1, 0, 0), up: Vec3(0, 1, 0), forward: Vec3(0, 0, 1), focal: 100,
                                    centre: Vec2(Float(width) / 2, Float(height) / 2), near: 0.1)
            rasterizer.draw(mesh, projection: camera, into: frame, settings: .init(samples: 3)) { _ in SIMD4(1, 1, 1, 1) }
        }
        let growing = Rasterizer()
        for step in 0..<40 { try draw(growing, width: 800 + step * 12, height: 760 + step * 11) }
        let fresh = Rasterizer()
        try draw(fresh, width: 800 + 39 * 12, height: 760 + 39 * 11)
        #expect(growing.scratchBytes <= fresh.scratchBytes + 6_000_000, "\(growing.scratchBytes) bytes against \(fresh.scratchBytes)")
    }

    @Test func aWidePictureUsesThinBandsSoThatTheScratchMemoryStaysSmall() throws {
        let mesh = TriangleMesh(positions: [Vec3(-1, -1, 5), Vec3(1, -1, 5), Vec3(0, 1, 5)], normals: [Vec3](repeating: Vec3(0, 0, -1), count: 3),
                                indices: [0, 2, 1], materials: [0])
        let (width, height) = (4184, 2580)
        let frame = try #require(FrameBuffer(width: width, height: height))
        let camera = Projection(eye: .zero, right: Vec3(1, 0, 0), up: Vec3(0, 1, 0), forward: Vec3(0, 0, 1), focal: 1000,
                                centre: Vec2(Float(width) / 2, Float(height) / 2), near: 0.1)
        let rasterizer = Rasterizer()
        rasterizer.draw(mesh, projection: camera, into: frame, settings: .init(samples: 2)) { _ in SIMD4(1, 1, 1, 1) }
        #expect(rasterizer.scratchBytes < 40_000_000, "\(rasterizer.scratchBytes / 1_000_000) MB of scratch")
    }
}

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
        let joined = a.appending(b)
        #expect(Array(joined.indices) == [0, 1, 2, 3, 5, 4])
        #expect(Array(joined.materials) == [3, 5])
        #expect(Array(joined.occlusion) == [1, 1, 1, 0.5, 0.5, 0.5])
        #expect(joined.triangleCount == 2)
    }
}

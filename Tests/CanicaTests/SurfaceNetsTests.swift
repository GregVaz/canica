import simd
import Testing
@testable import Canica

@Suite struct SurfaceNetsTests {
    private func sphereMesh(radius: Float = 10, voxel: Float = 1) -> MeshData {
        SurfaceNets.mesh(of: SDF.sphere(center: Vec3(0.3, -0.2, 0.1), radius: radius),
                         lower: Vec3(repeating: -radius - 2), upper: Vec3(repeating: radius + 2), voxel: voxel)
    }

    @Test func verticesLieOnTheSurfaceOfTheSphere() {
        let mesh = sphereMesh()
        #expect(mesh.positions.count > 500)
        for position in mesh.positions {
            #expect(abs(simd_length(position - Vec3(0.3, -0.2, 0.1)) - 10) < 0.05)
        }
    }

    @Test func normalsPointOutwardsAndAreUnitLength() {
        let mesh = sphereMesh()
        for (position, normal) in zip(mesh.positions, mesh.normals) {
            #expect(abs(simd_length(normal) - 1) < 1e-3)
            #expect(simd_dot(normal, simd_normalize(position - Vec3(0.3, -0.2, 0.1))) > 0.99)
        }
    }

    @Test func trianglesWindCounterClockwiseSeenFromOutside() {
        let mesh = sphereMesh()
        var volume: Float = 0
        for index in stride(from: 0, to: mesh.indices.count, by: 3) {
            let a = mesh.positions[Int(mesh.indices[index])], b = mesh.positions[Int(mesh.indices[index + 1])]
            let c = mesh.positions[Int(mesh.indices[index + 2])]
            volume += simd_dot(a, simd_cross(b, c)) / 6
        }
        let expected = 4 / 3 * Float.pi * 1000
        #expect(abs(volume - expected) / expected < 0.03)
    }

    @Test func theMeshIsClosed() {
        let mesh = sphereMesh()
        var uses: [UInt64: Int] = [:]
        for index in stride(from: 0, to: mesh.indices.count, by: 3) {
            for (from, to) in [(0, 1), (1, 2), (2, 0)] {
                let a = UInt64(mesh.indices[index + from]), b = UInt64(mesh.indices[index + to])
                uses[min(a, b) << 32 | max(a, b), default: 0] += 1
            }
        }
        #expect(uses.values.allSatisfy { $0 == 2 })
    }

    @Test func noVertexIsLeftUnused() {
        let mesh = sphereMesh()
        #expect(Set(mesh.indices).count == mesh.positions.count)
    }

    @Test func aFieldWithoutASurfaceGivesAnEmptyMesh() {
        let mesh = SurfaceNets.mesh(of: SDF.sphere(center: Vec3(100, 0, 0), radius: 1), lower: .zero, upper: Vec3(repeating: 10), voxel: 1)
        #expect(mesh.isEmpty)
    }

    @Test func aFinerGridFollowsTheSurfaceMoreClosely() {
        // A box has sharp edges: the finer mesh has more triangles and stays on the faces.
        let box = SDF.box(center: .zero, half: Vec3(4, 3, 2))
        let coarse = SurfaceNets.mesh(of: box, lower: Vec3(repeating: -6), upper: Vec3(repeating: 6), voxel: 1)
        let fine = SurfaceNets.mesh(of: box, lower: Vec3(repeating: -6), upper: Vec3(repeating: 6), voxel: 0.5)
        #expect(fine.triangleCount > coarse.triangleCount * 3)
        for position in fine.positions { #expect(abs(box(position)) < 0.1) }
    }
}

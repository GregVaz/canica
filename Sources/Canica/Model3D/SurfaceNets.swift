import Dispatch
import simd

/// Triangles with one normal per vertex.
struct MeshData: Sendable {
    var positions: [Vec3] = []
    var normals: [Vec3] = []
    var uvs: [Vec2] = []
    /// 1 where the surface is open, towards 0 where it is closed in. Filled after the mesh is made.
    var occlusion: [Float] = []
    var indices: [UInt32] = []

    var isEmpty: Bool { indices.isEmpty }
    var triangleCount: Int { indices.count / 3 }
}

/// Turns a signed distance field into a triangle mesh with surface nets: one vertex per grid cell
/// that the surface crosses, joined by quads across every edge where the sign changes. Vertices are
/// then moved onto the exact surface and shaded with the gradient of the field, so the grid does
/// not show.
enum SurfaceNets {
    /// - Parameters:
    ///   - lower, upper: The box to sample, in millimetres. The surface must stay inside it.
    ///   - voxel: Size of a grid cell.
    static func mesh(of field: @escaping Field, lower: Vec3, upper: Vec3, voxel: Float) -> MeshData {
        let span = (upper - lower) / voxel
        let nx = Int(span.x.rounded(.up)) + 2, ny = Int(span.y.rounded(.up)) + 2, nz = Int(span.z.rounded(.up)) + 2
        let values = sample(field, lower: lower, voxel: voxel, nx: nx, ny: ny, nz: nz)

        func at(_ x: Int, _ y: Int, _ z: Int) -> Float { values[(z * ny + y) * nx + x] }
        let strideY = nx, strideZ = nx * ny

        // One vertex per crossed cell, at the mean of the edge crossings.
        var cellVertex = [Int32](repeating: -1, count: nx * ny * nz)
        var positions: [Vec3] = []
        let corners: [(Int, Int, Int)] = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
        let edges: [(Int, Int)] = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
        var cornerValues = [Float](repeating: 0, count: 8)
        for z in 0..<nz - 1 {
            for y in 0..<ny - 1 {
                for x in 0..<nx - 1 {
                    var mask = 0
                    for (index, corner) in corners.enumerated() {
                        let value = at(x + corner.0, y + corner.1, z + corner.2)
                        cornerValues[index] = value
                        if value < 0 { mask |= 1 << index }
                    }
                    if mask == 0 || mask == 255 { continue }
                    var sum = Vec3.zero
                    var crossings: Float = 0
                    for (a, b) in edges where (cornerValues[a] < 0) != (cornerValues[b] < 0) {
                        let t = cornerValues[a] / (cornerValues[a] - cornerValues[b])
                        let ca = corners[a], cb = corners[b]
                        let from = Vec3(Float(ca.0), Float(ca.1), Float(ca.2))
                        let to = Vec3(Float(cb.0), Float(cb.1), Float(cb.2))
                        sum += from * (1 - t) + to * t
                        crossings += 1
                    }
                    let local = sum / crossings
                    cellVertex[(z * ny + y) * nx + x] = Int32(positions.count)
                    positions.append(lower + (Vec3(Float(x), Float(y), Float(z)) + local) * voxel)
                }
            }
        }

        // One quad around each grid edge whose ends lie on different sides of the surface.
        var indices: [UInt32] = []
        indices.reserveCapacity(positions.count * 6)
        func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int, flip: Bool) {
            let va = cellVertex[a], vb = cellVertex[b], vc = cellVertex[c], vd = cellVertex[d]
            if va < 0 || vb < 0 || vc < 0 || vd < 0 { return }
            let ia = UInt32(va), ib = UInt32(vb), ic = UInt32(vc), id = UInt32(vd)
            if flip {
                indices += [ia, id, ic, ia, ic, ib]
            } else {
                indices += [ia, ib, ic, ia, ic, id]
            }
        }
        for z in 1..<nz - 1 {
            for y in 1..<ny - 1 {
                for x in 1..<nx - 1 {
                    let here = at(x, y, z) < 0
                    let cell = (z * ny + y) * nx + x
                    if here != (at(x + 1, y, z) < 0) {
                        quad(cell - strideY - strideZ, cell - strideZ, cell, cell - strideY, flip: !here)
                    }
                    if here != (at(x, y + 1, z) < 0) {
                        quad(cell - strideZ - 1, cell - 1, cell, cell - strideZ, flip: !here)
                    }
                    if here != (at(x, y, z + 1) < 0) {
                        quad(cell - 1 - strideY, cell - strideY, cell, cell - 1, flip: !here)
                    }
                }
            }
        }

        let (projected, normals) = refine(positions, with: field, voxel: voxel)
        var mesh = MeshData(positions: projected, normals: normals, uvs: [], indices: indices)
        mesh.dropUnusedVertices()
        return mesh
    }

    /// Samples the field on the grid. Blocks far from the surface are filled from one sample instead.
    private static func sample(_ field: @escaping Field, lower: Vec3, voxel: Float, nx: Int, ny: Int, nz: Int) -> [Float] {
        let block = 6
        let blocksX = (nx + block - 1) / block, blocksY = (ny + block - 1) / block, blocksZ = (nz + block - 1) / block
        // The fields are not exact distances: keep a wide margin before trusting a far block.
        let reach = Float(block) * voxel * 0.87 * 1.6
        let values = UnsafeMutableBufferPointer<Float>.allocate(capacity: nx * ny * nz)
        defer { values.deallocate() }
        nonisolated(unsafe) let output = values
        DispatchQueue.concurrentPerform(iterations: blocksX * blocksY * blocksZ) { index in
            let bx = index % blocksX, by = (index / blocksX) % blocksY, bz = index / (blocksX * blocksY)
            let x0 = bx * block, y0 = by * block, z0 = bz * block
            let x1 = min(x0 + block, nx), y1 = min(y0 + block, ny), z1 = min(z0 + block, nz)
            let middle = lower + Vec3(Float(x0 + x1 - 1), Float(y0 + y1 - 1), Float(z0 + z1 - 1)) * 0.5 * voxel
            let centre = field(middle)
            let far = abs(centre) > reach
            for z in z0..<z1 {
                for y in y0..<y1 {
                    for x in x0..<x1 {
                        output[(z * ny + y) * nx + x] = far ? centre : field(lower + Vec3(Float(x), Float(y), Float(z)) * voxel)
                    }
                }
            }
        }
        return Array(values)
    }

    /// Moves each vertex onto the surface and reads its normal from the field.
    private static func refine(_ positions: [Vec3], with field: @escaping Field, voxel: Float) -> ([Vec3], [Vec3]) {
        let count = positions.count
        var moved = positions
        var normals = [Vec3](repeating: Vec3(0, 1, 0), count: count)
        let chunk = 2048
        moved.withUnsafeMutableBufferPointer { movedBuffer in
            normals.withUnsafeMutableBufferPointer { normalBuffer in
                nonisolated(unsafe) let movedOut = movedBuffer
                nonisolated(unsafe) let normalOut = normalBuffer
                DispatchQueue.concurrentPerform(iterations: (count + chunk - 1) / chunk) { block in
                    for index in block * chunk..<min((block + 1) * chunk, count) {
                        var p = positions[index]
                        for _ in 0..<2 {
                            let distance = field(p)
                            // Never move further than a cell: near creases the field is not a true distance.
                            let step = min(max(distance, -voxel), voxel)
                            p -= SDF.normal(of: field, at: p) * step * 0.9
                        }
                        movedOut[index] = p
                        normalOut[index] = SDF.normal(of: field, at: p)
                    }
                }
            }
        }
        return (moved, normals)
    }
}

extension MeshData {
    /// Removes vertices that no triangle uses.
    mutating func dropUnusedVertices() {
        var remap = [Int32](repeating: -1, count: positions.count)
        var newPositions: [Vec3] = [], newNormals: [Vec3] = [], newUVs: [Vec2] = []
        for (index, vertex) in indices.enumerated() {
            let old = Int(vertex)
            if remap[old] < 0 {
                remap[old] = Int32(newPositions.count)
                newPositions.append(positions[old])
                newNormals.append(normals[old])
                if !uvs.isEmpty { newUVs.append(uvs[old]) }
            }
            indices[index] = UInt32(remap[old])
        }
        positions = newPositions
        normals = newNormals
        uvs = newUVs
    }
}

import Dispatch
import simd

/// Triangles with one normal per vertex.
struct MeshData: Sendable {
    var positions: [Vec3] = []
    var normals: [Vec3] = []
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
    ///   - normalStep: How far apart the samples are that give the normals. A field made of grids has a facet
    ///     in every cell, and a step of about a cell smooths them out.
    ///   - lower, upper: The box to sample, in millimetres. The surface must stay inside it.
    ///   - voxel: Size of a grid cell.
    ///   - isCancelled: Asked once per slice of the grid; true gives up with an empty mesh.
    static func mesh(of field: @escaping Field, lower: Vec3, upper: Vec3, voxel: Float, normalStep: Float = 0.12,
                     isCancelled: @Sendable () -> Bool = { false }) -> MeshData {
        let span = (upper - lower) / voxel
        let nx = Int(span.x.rounded(.up)) + 2, ny = Int(span.y.rounded(.up)) + 2, nz = Int(span.z.rounded(.up)) + 2
        // The grids are the big transients of building a mesh: in page memory, they go back to the system when done.
        guard let valueMemory = PageMemory(bytes: nx * ny * nz * MemoryLayout<Float>.stride),
              let vertexMemory = PageMemory(bytes: nx * ny * nz * MemoryLayout<Int32>.stride) else { return MeshData() }
        let values = valueMemory.slab(of: Float.self, count: nx * ny * nz)
        sample(field, into: values, lower: lower, voxel: voxel, nx: nx, ny: ny, nz: nz)

        func at(_ x: Int, _ y: Int, _ z: Int) -> Float { values[(z * ny + y) * nx + x] }
        let strideY = nx, strideZ = nx * ny

        // One vertex per crossed cell, at the mean of the edge crossings.
        let cellVertex = vertexMemory.slab(of: Int32.self, count: nx * ny * nz)
        cellVertex.fill(-1, in: 0..<nx * ny * nz)
        let positions = PageBuffer<Vec3>(capacity: nx * ny * nz / 40)
        let corners: [(Int, Int, Int)] = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
        let edges: [(Int, Int)] = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
        var cornerValues = [Float](repeating: 0, count: 8)
        for z in 0..<nz - 1 {
            if isCancelled() { return MeshData() }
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
        let indices = PageBuffer<UInt32>(capacity: positions.count * 6)
        func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int, flip: Bool) {
            let va = cellVertex[a], vb = cellVertex[b], vc = cellVertex[c], vd = cellVertex[d]
            if va < 0 || vb < 0 || vc < 0 || vd < 0 { return }
            let ia = UInt32(va), ib = UInt32(vb), ic = UInt32(vc), id = UInt32(vd)
            for corner in flip ? [ia, id, ic, ia, ic, ib] : [ia, ib, ic, ia, ic, id] { indices.append(corner) }
        }
        for z in 1..<nz - 1 {
            if isCancelled() { return MeshData() }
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

        let (moved, normals) = refine(positions, with: field, voxel: voxel, normalStep: normalStep)

        // Keep only the vertices that a triangle uses, in the order they first appear.
        let remap = Slab<Int32>(count: positions.count)
        remap.fill(-1, in: 0..<positions.count)
        let keptPositions = PageBuffer<Vec3>(capacity: positions.count), keptNormals = PageBuffer<Vec3>(capacity: positions.count)
        let finalIndices = PageBuffer<UInt32>(capacity: indices.count)
        for position in 0..<indices.count {
            let old = Int(indices[position])
            if remap[old] < 0 {
                remap[old] = Int32(keptPositions.count)
                keptPositions.append(moved[old])
                keptNormals.append(normals[old])
            }
            finalIndices.append(UInt32(remap[old]))
        }
        return MeshData(positions: keptPositions.array(), normals: keptNormals.array(), indices: finalIndices.array())
    }

    /// Samples the field on the grid. Blocks far from the surface are filled from one sample instead.
    private static func sample(_ field: @escaping Field, into values: Slab<Float>, lower: Vec3, voxel: Float, nx: Int, ny: Int, nz: Int) {
        let block = 6
        let blocksX = (nx + block - 1) / block, blocksY = (ny + block - 1) / block, blocksZ = (nz + block - 1) / block
        // The fields are not exact distances: keep a wide margin before trusting a far block.
        let reach = Float(block) * voxel * 0.87 * 1.6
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
                        values[(z * ny + y) * nx + x] = far ? centre : field(lower + Vec3(Float(x), Float(y), Float(z)) * voxel)
                    }
                }
            }
        }
    }

    /// Moves each vertex onto the surface and reads its normal from the field.
    private static func refine(_ positions: PageBuffer<Vec3>, with field: @escaping Field, voxel: Float, normalStep: Float) -> (Slab<Vec3>, Slab<Vec3>) {
        let count = positions.count, source = positions.slab
        let moved = Slab<Vec3>(count: count), normals = Slab<Vec3>(count: count)
        let chunk = 2048
        DispatchQueue.concurrentPerform(iterations: (count + chunk - 1) / chunk) { block in
            for index in block * chunk..<min((block + 1) * chunk, count) {
                var p = source[index]
                for _ in 0..<2 {
                    let distance = field(p)
                    // Never move further than a cell: near creases the field is not a true distance.
                    let step = min(max(distance, -voxel), voxel)
                    p -= SDF.normal(of: field, at: p, epsilon: normalStep) * step * 0.9
                }
                moved[index] = p
                normals[index] = SDF.normal(of: field, at: p, epsilon: normalStep)
            }
        }
        return (moved, normals)
    }
}

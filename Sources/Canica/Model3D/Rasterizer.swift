import Dispatch
import Foundation
import simd

/// Indexed triangles with a normal and an occlusion factor per vertex, and a material number per triangle.
/// The data sits in page memory, so that it goes back to the system when the mesh is dropped.
struct TriangleMesh: Sendable {
    /// A piece of a mesh, as plain arrays, to be joined with others.
    struct Part {
        var positions: [Vec3]
        var normals: [Vec3]
        /// 1 where the surface is open, towards 0 where it is closed in. Empty means open everywhere.
        var occlusion: [Float] = []
        var indices: [UInt32]
        var materials: [UInt8]

        init(positions: [Vec3], normals: [Vec3], occlusion: [Float] = [], indices: [UInt32], materials: [UInt8]) {
            self.positions = positions
            self.normals = normals
            self.occlusion = occlusion
            self.indices = indices
            self.materials = materials
        }

        init(_ data: MeshData, material: UInt8) {
            self.init(positions: data.positions, normals: data.normals, occlusion: data.occlusion, indices: data.indices,
                      materials: [UInt8](repeating: material, count: data.indices.count / 3))
        }
    }

    let positions: Slab<Vec3>
    let normals: Slab<Vec3>
    /// Empty means open everywhere.
    let occlusion: Slab<Float>
    let indices: Slab<UInt32>
    let materials: Slab<UInt8>

    var triangleCount: Int { indices.count / 3 }

    /// The parts joined in one mesh, in order.
    init(parts: [Part]) {
        let vertexCount = parts.reduce(0) { $0 + $1.positions.count }
        let hasOcclusion = parts.contains { !$0.occlusion.isEmpty }
        positions = Slab(count: vertexCount)
        normals = Slab(count: vertexCount)
        occlusion = Slab(count: hasOcclusion ? vertexCount : 0)
        indices = Slab(count: parts.reduce(0) { $0 + $1.indices.count })
        materials = Slab(count: parts.reduce(0) { $0 + $1.materials.count })
        var vertexBase = 0, indexBase = 0, triangleBase = 0
        for part in parts {
            positions.copy(part.positions, to: vertexBase)
            normals.copy(part.normals, to: vertexBase)
            if hasOcclusion {
                occlusion.copy(part.occlusion.isEmpty ? [Float](repeating: 1, count: part.positions.count) : part.occlusion, to: vertexBase)
            }
            for (offset, vertex) in part.indices.enumerated() { indices[indexBase + offset] = vertex + UInt32(vertexBase) }
            materials.copy(part.materials, to: triangleBase)
            vertexBase += part.positions.count
            indexBase += part.indices.count
            triangleBase += part.materials.count
        }
    }

    /// Meshes joined in one, in order, copying straight from page memory to page memory.
    init(joining meshes: [TriangleMesh]) {
        let vertexCount = meshes.reduce(0) { $0 + $1.positions.count }
        let hasOcclusion = meshes.contains { $0.occlusion.count > 0 }
        positions = Slab(count: vertexCount)
        normals = Slab(count: vertexCount)
        occlusion = Slab(count: hasOcclusion ? vertexCount : 0)
        indices = Slab(count: meshes.reduce(0) { $0 + $1.indices.count })
        materials = Slab(count: meshes.reduce(0) { $0 + $1.materials.count })
        var vertexBase = 0, indexBase = 0, triangleBase = 0
        for mesh in meshes {
            positions.copy(mesh.positions, to: vertexBase)
            normals.copy(mesh.normals, to: vertexBase)
            if hasOcclusion {
                if mesh.occlusion.count > 0 {
                    occlusion.copy(mesh.occlusion, to: vertexBase)
                } else {
                    occlusion.fill(1, in: vertexBase..<vertexBase + mesh.positions.count)
                }
            }
            for offset in 0..<mesh.indices.count { indices[indexBase + offset] = mesh.indices[offset] + UInt32(vertexBase) }
            materials.copy(mesh.materials, to: triangleBase)
            vertexBase += mesh.positions.count
            indexBase += mesh.indices.count
            triangleBase += mesh.materials.count
        }
    }

    init(positions: [Vec3], normals: [Vec3], occlusion: [Float] = [], indices: [UInt32], materials: [UInt8]) {
        self.init(parts: [Part(positions: positions, normals: normals, occlusion: occlusion, indices: indices, materials: materials)])
    }

    /// This mesh followed by another.
    func appending(_ other: TriangleMesh) -> TriangleMesh {
        TriangleMesh(joining: [self, other])
    }

    /// Memory taken, in bytes.
    var byteCount: Int {
        positions.count * MemoryLayout<Vec3>.stride + normals.count * MemoryLayout<Vec3>.stride + occlusion.count * 4
            + indices.count * 4 + materials.count
    }
}

extension MeshData {
    func triangles(material: UInt8) -> TriangleMesh { TriangleMesh(parts: [TriangleMesh.Part(self, material: material)]) }
}

/// A pinhole camera: `focal` is the number of pixels per unit at depth 1, and `centre` the pixel the
/// forward axis goes through. Nothing nearer than `near` along `forward` is drawn.
struct Projection: Sendable, Equatable {
    var eye: Vec3
    var right: Vec3, up: Vec3, forward: Vec3
    var focal: Float
    var centre: Vec2
    var near: Float
}

/// What a sample of the picture shows: a point of one triangle, by its barycentric coordinates
/// (the weights of the second and third corner; the first gets the rest), seen in perspective.
struct Fragment: Sendable {
    var triangle: Int
    var b1: Float
    var b2: Float
    /// 1 over the distance along the forward axis. Larger is nearer.
    var inverseDepth: Float
}

/// A triangle on the sample grid, in fixed point with 8 bits of fraction, with its corners in an order
/// whose area is positive. Pure integer arithmetic decides coverage, so triangles that share an edge
/// never leave a hole or cover a sample twice.
struct ScreenTriangle: Sendable {
    static let fraction = 8
    static let one = Int(1) << fraction

    var x: SIMD3<Int32>, y: SIMD3<Int32>
    /// 1 over the depth at each corner, and the second and third barycentric weight of the corner
    /// of the original triangle, already divided by its depth.
    var inverseDepth: SIMD3<Float>
    var u: SIMD3<Float>, v: SIMD3<Float>
    var triangle: UInt32
    var area: Int

    /// Nil for a triangle without area, or one that faces away when `culling` is on. Front faces are
    /// counter-clockwise as seen, that is, they have a negative area on a grid whose y points down.
    init?(x: SIMD3<Int32>, y: SIMD3<Int32>, inverseDepth: SIMD3<Float>, u: SIMD3<Float>, v: SIMD3<Float>,
          triangle: UInt32, culling: Bool) {
        let raw = (Int(x[1]) - Int(x[0])) * (Int(y[2]) - Int(y[0])) - (Int(y[1]) - Int(y[0])) * (Int(x[2]) - Int(x[0]))
        if raw == 0 || (culling && raw > 0) { return nil }
        let order = raw < 0 ? SIMD3<Int>(0, 2, 1) : SIMD3<Int>(0, 1, 2)
        self.x = SIMD3(x[order[0]], x[order[1]], x[order[2]])
        self.y = SIMD3(y[order[0]], y[order[1]], y[order[2]])
        self.inverseDepth = SIMD3(inverseDepth[order[0]], inverseDepth[order[1]], inverseDepth[order[2]])
        self.u = SIMD3(u[order[0]], u[order[1]], u[order[2]])
        self.v = SIMD3(v[order[0]], v[order[1]], v[order[2]])
        self.triangle = triangle
        area = abs(raw)
    }

    /// For tests: corners given in samples, any orientation.
    init?(corners: (Vec2, Vec2, Vec2)) {
        func fixed(_ p: Vec2) -> (Int32, Int32) { (Int32((p.x * Float(Self.one)).rounded()), Int32((p.y * Float(Self.one)).rounded())) }
        let a = fixed(corners.0), b = fixed(corners.1), c = fixed(corners.2)
        self.init(x: SIMD3(a.0, b.0, c.0), y: SIMD3(a.1, b.1, c.1), inverseDepth: SIMD3(repeating: 1), u: .zero, v: .zero,
                  triangle: 0, culling: false)
    }

    /// The edge functions at a sample centre, and how they change one sample to the right and one down.
    fileprivate struct Edges {
        var value: SIMD3<Int>
        var stepX: SIMD3<Int>, stepY: SIMD3<Int>
        /// Zero where the edge belongs to this triangle, one where it belongs to the neighbour.
        var threshold: SIMD3<Int>
    }

    fileprivate func edges(atSampleX sx: Int, y sy: Int) -> Edges {
        let px = sx * Self.one + Self.one / 2, py = sy * Self.one + Self.one / 2
        var edges = Edges(value: .zero, stepX: .zero, stepY: .zero, threshold: .zero)
        for corner in 0..<3 {
            let from = (corner + 1) % 3, to = (corner + 2) % 3
            let dx = Int(x[to]) - Int(x[from]), dy = Int(y[to]) - Int(y[from])
            edges.value[corner] = dx * (py - Int(y[from])) - dy * (px - Int(x[from]))
            edges.stepX[corner] = -dy * Self.one
            edges.stepY[corner] = dx * Self.one
            // An edge belongs to the triangle on one side only: the one for which it points up, or right when flat.
            edges.threshold[corner] = (dy < 0 || (dy == 0 && dx > 0)) ? 0 : 1
        }
        return edges
    }

    /// Whether the centre of a sample of the grid is inside.
    func covers(x sx: Int, y sy: Int) -> Bool {
        let edges = edges(atSampleX: sx, y: sy)
        return edges.value[0] >= edges.threshold[0] && edges.value[1] >= edges.threshold[1] && edges.value[2] >= edges.threshold[2]
    }

    /// The samples whose centres can be inside, not clamped to the grid. Empty when a bound crosses the other.
    fileprivate var sampleBounds: (minColumn: Int, maxColumn: Int, minRow: Int, maxRow: Int) {
        let half = Self.one / 2
        func low(_ a: Int32, _ b: Int32, _ c: Int32) -> Int { (Int(min(a, b, c)) - half + Self.one - 1) >> Self.fraction }
        func high(_ a: Int32, _ b: Int32, _ c: Int32) -> Int { (Int(max(a, b, c)) - half) >> Self.fraction }
        return (low(x[0], x[1], x[2]), high(x[0], x[1], x[2]), low(y[0], y[1], y[2]), high(y[0], y[1], y[2]))
    }
}

/// One sample of the visibility buffer of a band.
private struct VisibleSample {
    var inverseDepth: Float
    var triangle: UInt32
    var b1: Float
    var b2: Float

    static let none = VisibleSample(inverseDepth: 0, triangle: .max, b1: 0, b2: 0)
}

/// A vertex on the sample grid. `inverseDepth` is 0 for one nearer than the near plane.
private struct ProjectedVertex {
    var x: Int32
    var y: Int32
    var inverseDepth: Float
}

/// A software rasterizer. It works in four steps, each spread over all cores:
///
/// 1. every vertex is moved to the screen;
/// 2. each triangle is classified (culled, clipped, or kept) and sorted into the bands of rows it touches;
/// 3. each band, on its own thread, finds the nearest triangle at every sample and remembers only which
///    one it is and where, not its colour;
/// 4. the same band then shades each visible surface once and averages the samples of every pixel in linear light.
///
/// A band only ever touches its own rows, so the result does not depend on how many bands there are.
final class Rasterizer: Sendable {
    struct Settings: Sendable {
        /// Samples per pixel along each axis: 2 means 2x2.
        var samples = 2
        /// How many bands of rows to split the picture in. Nil picks one from the height.
        var bands: Int?
        var cullsBackFaces = true
    }

    typealias Shader = @Sendable (Fragment) -> SIMD4<Float>

    /// Memory a band may take for its samples: wide pictures get thinner bands, so that every worker's share stays small.
    static let bandBytes = 1_500_000
    private let scratch = ScratchPool()

    /// Draws the mesh into the frame buffer, which it overwrites. `shade` receives a visible point and gives its
    /// colour in linear light, not premultiplied, with an alpha.
    func draw(_ mesh: TriangleMesh, projection: Projection, into frame: FrameBuffer, settings: Settings = Settings(), shade: @escaping Shader) {
        defer { scratch.finishPicture() }
        let samples = min(max(settings.samples, 1), 4)
        let width = frame.width, height = frame.height
        let sampleWidth = width * samples
        let thickest = max(Self.bandBytes / (sampleWidth * samples * MemoryLayout<VisibleSample>.stride), 1)
        let bandCount = min(max(settings.bands ?? (height + min(thickest, 16) - 1) / min(thickest, 16), 1), height)
        let bandRows = (height + bandCount - 1) / bandCount
        let bands = (height + bandRows - 1) / bandRows

        let vertexCount = mesh.positions.count, triangleCount = mesh.triangleCount
        guard triangleCount > 0,
              let vertexMemory = scratch.borrow(bytes: vertexCount * MemoryLayout<ProjectedVertex>.stride),
              let rangeMemory = scratch.borrow(bytes: triangleCount * 4) else {
            frame.pixels.fill(0, in: 0..<width * height)
            return
        }
        defer {
            scratch.giveBack(vertexMemory)
            scratch.giveBack(rangeMemory)
        }
        let vertices = vertexMemory.slab(of: ProjectedVertex.self, count: vertexCount)
        // First and last band of each triangle, packed; `skipped` and `needsClipping` stand for the rest.
        let ranges = rangeMemory.slab(of: UInt32.self, count: triangleCount)
        let skipped: UInt32 = 0xFFFF, needsClipping: UInt32 = 0xFFFE
        let sampleHeight = height * samples
        let culling = settings.cullsBackFaces

        // 1. Vertices.
        let chunk = 8192
        DispatchQueue.concurrentPerform(iterations: (vertexCount + chunk - 1) / chunk) { block in
            for index in block * chunk..<min((block + 1) * chunk, vertexCount) {
                vertices[index] = Self.project(mesh.positions[index], projection, samples: samples)
            }
        }

        // 2. Triangles.
        let sampleChunk = 4096
        DispatchQueue.concurrentPerform(iterations: (triangleCount + sampleChunk - 1) / sampleChunk) { block in
            for index in block * sampleChunk..<min((block + 1) * sampleChunk, triangleCount) {
                let a = vertices[Int(mesh.indices[index * 3])], b = vertices[Int(mesh.indices[index * 3 + 1])],
                    c = vertices[Int(mesh.indices[index * 3 + 2])]
                if a.inverseDepth == 0 || b.inverseDepth == 0 || c.inverseDepth == 0 {
                    ranges[index] = (a.inverseDepth == 0 && b.inverseDepth == 0 && c.inverseDepth == 0) ? skipped : needsClipping
                    continue
                }
                ranges[index] = Self.bandRange(Int(a.x), Int(a.y), Int(b.x), Int(b.y), Int(c.x), Int(c.y), culling: culling,
                                               sampleWidth: sampleWidth, sampleHeight: sampleHeight, samples: samples,
                                               bandRows: bandRows, bands: bands, skipped: skipped)
            }
        }

        // Triangles that cross the near plane are cut and become a few more screen triangles.
        var clipped: [ScreenTriangle] = []
        var clippedRanges: [(first: Int, last: Int)] = []
        for index in 0..<triangleCount where ranges[index] == needsClipping {
            for piece in Self.clip(mesh, triangle: index, projection, samples: samples, culling: culling) {
                let bounds = piece.sampleBounds
                guard bounds.maxColumn >= 0, bounds.minColumn < sampleWidth, bounds.maxRow >= 0, bounds.minRow < sampleHeight,
                      bounds.minRow <= bounds.maxRow else { continue }
                let first = max(bounds.minRow, 0) / (bandRows * samples)
                let last = min(bounds.maxRow, sampleHeight - 1) / (bandRows * samples)
                clipped.append(piece)
                clippedRanges.append((first, last))
            }
            ranges[index] = skipped
        }

        // Sort the triangles into the bands they touch, keeping their order.
        var counts = [Int](repeating: 0, count: bands + 1)
        for index in 0..<triangleCount where ranges[index] != skipped {
            let packed = ranges[index]
            for band in Int(packed & 0xFFFF)...Int(packed >> 16) { counts[band + 1] += 1 }
        }
        for range in clippedRanges { for band in range.first...range.last { counts[band + 1] += 1 } }
        for band in 0..<bands { counts[band + 1] += counts[band] }
        let starts = counts
        let total = starts[bands]
        guard let binMemory = scratch.borrow(bytes: max(total, 1) * 4) else {
            frame.pixels.fill(0, in: 0..<width * height)
            return
        }
        defer { scratch.giveBack(binMemory) }
        let bin = binMemory.slab(of: UInt32.self, count: max(total, 1))
        var next = starts
        for index in 0..<triangleCount where ranges[index] != skipped {
            let packed = ranges[index]
            for band in Int(packed & 0xFFFF)...Int(packed >> 16) {
                bin[next[band]] = UInt32(index)
                next[band] += 1
            }
        }
        let clippedFlag: UInt32 = 0x8000_0000
        for (index, range) in clippedRanges.enumerated() {
            for band in range.first...range.last {
                bin[next[band]] = UInt32(index) | clippedFlag
                next[band] += 1
            }
        }

        // 3 and 4. Bands.
        let bandBytes = sampleWidth * bandRows * samples * MemoryLayout<VisibleSample>.stride
        let clippedPieces = clipped
        DispatchQueue.concurrentPerform(iterations: bands) { band in
            let firstRow = band * bandRows, lastRow = min(firstRow + bandRows, height)
            guard let memory = scratch.borrow(bytes: bandBytes) else {
                frame.pixels.fill(0, in: firstRow * width..<lastRow * width)
                return
            }
            defer { scratch.giveBack(memory) }
            let visible = memory.slab(of: VisibleSample.self, count: sampleWidth * bandRows * samples)
            let sampleRows = (firstRow * samples)..<(lastRow * samples)
            visible.fill(.none, in: 0..<sampleWidth * sampleRows.count)

            for position in starts[band]..<starts[band + 1] {
                let entry = bin[position]
                let screen: ScreenTriangle?
                if entry & clippedFlag != 0 {
                    screen = clippedPieces[Int(entry & ~clippedFlag)]
                } else {
                    let i = Int(entry) * 3
                    let a = vertices[Int(mesh.indices[i])], b = vertices[Int(mesh.indices[i + 1])], c = vertices[Int(mesh.indices[i + 2])]
                    screen = ScreenTriangle(x: SIMD3(a.x, b.x, c.x), y: SIMD3(a.y, b.y, c.y),
                                            inverseDepth: SIMD3(a.inverseDepth, b.inverseDepth, c.inverseDepth),
                                            u: SIMD3(0, b.inverseDepth, 0), v: SIMD3(0, 0, c.inverseDepth), triangle: entry,
                                            culling: culling)
                }
                if let screen { Self.fill(screen, rows: sampleRows, width: sampleWidth, into: visible) }
            }
            Self.resolve(visible, mesh: mesh, rows: firstRow..<lastRow, frame: frame, samples: samples, shade: shade)
        }
    }

    /// Unmaps the scratch memory that is kept between pictures.
    func release() { scratch.release() }

    /// Bytes of scratch memory kept between pictures.
    var scratchBytes: Int { scratch.idleBytes }

    // MARK: Steps

    private static func project(_ point: Vec3, _ camera: Projection, samples: Int) -> ProjectedVertex {
        let offset = point - camera.eye
        let depth = simd_dot(offset, camera.forward)
        guard depth >= camera.near else { return ProjectedVertex(x: 0, y: 0, inverseDepth: 0) }
        return screenVertex(x: simd_dot(offset, camera.right), y: simd_dot(offset, camera.up), depth: depth, camera, samples: samples)
    }

    private static func screenVertex(x: Float, y: Float, depth: Float, _ camera: Projection, samples: Int) -> ProjectedVertex {
        let inverse = 1 / depth
        let scale = camera.focal * inverse
        // Beyond this the fixed point arithmetic could overflow; such a triangle is far outside the picture anyway.
        let limit: Float = 100_000
        func fixed(_ value: Float) -> Int32 {
            Int32((min(max(value * Float(samples), -limit), limit) * Float(ScreenTriangle.one)).rounded())
        }
        return ProjectedVertex(x: fixed(camera.centre.x + x * scale), y: fixed(camera.centre.y - y * scale), inverseDepth: inverse)
    }

    private static func bandRange(_ ax: Int, _ ay: Int, _ bx: Int, _ by: Int, _ cx: Int, _ cy: Int, culling: Bool,
                                  sampleWidth: Int, sampleHeight: Int, samples: Int, bandRows: Int, bands: Int,
                                  skipped: UInt32) -> UInt32 {
        let area = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
        if area == 0 || (culling && area > 0) { return skipped }
        let one = ScreenTriangle.one
        let left = min(ax, bx, cx), right = max(ax, bx, cx), top = min(ay, by, cy), bottom = max(ay, by, cy)
        if right < 0 || bottom < 0 || left >= sampleWidth * one || top >= sampleHeight * one { return skipped }
        let firstRow = max((top >> ScreenTriangle.fraction) - 1, 0), lastRow = min((bottom >> ScreenTriangle.fraction) + 1, sampleHeight - 1)
        let rowsPerBand = bandRows * samples
        return UInt32(min(firstRow / rowsPerBand, bands - 1)) | UInt32(min(lastRow / rowsPerBand, bands - 1)) << 16
    }

    /// Cuts a triangle at the near plane. The pieces keep the barycentric weights of the original corners.
    private static func clip(_ mesh: TriangleMesh, triangle index: Int, _ camera: Projection, samples: Int, culling: Bool) -> [ScreenTriangle] {
        struct Corner {
            var x: Float, y: Float, depth: Float
            var b1: Float, b2: Float
        }
        var polygon: [Corner] = []
        for corner in 0..<3 {
            let offset = mesh.positions[Int(mesh.indices[index * 3 + corner])] - camera.eye
            polygon.append(Corner(x: simd_dot(offset, camera.right), y: simd_dot(offset, camera.up), depth: simd_dot(offset, camera.forward),
                                  b1: corner == 1 ? 1 : 0, b2: corner == 2 ? 1 : 0))
        }
        var kept: [Corner] = []
        for i in 0..<3 {
            let a = polygon[i], b = polygon[(i + 1) % 3]
            let aIn = a.depth >= camera.near, bIn = b.depth >= camera.near
            if aIn { kept.append(a) }
            if aIn != bIn {
                let t = (camera.near - a.depth) / (b.depth - a.depth)
                kept.append(Corner(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, depth: camera.near,
                                   b1: a.b1 + (b.b1 - a.b1) * t, b2: a.b2 + (b.b2 - a.b2) * t))
            }
        }
        guard kept.count >= 3 else { return [] }
        let projected = kept.map { screenVertex(x: $0.x, y: $0.y, depth: $0.depth, camera, samples: samples) }
        var pieces: [ScreenTriangle] = []
        for i in 1..<kept.count - 1 {
            let corners = [0, i, i + 1]
            let piece = ScreenTriangle(x: SIMD3(corners.map { projected[$0].x }), y: SIMD3(corners.map { projected[$0].y }),
                                       inverseDepth: SIMD3(corners.map { projected[$0].inverseDepth }),
                                       u: SIMD3(corners.map { kept[$0].b1 * projected[$0].inverseDepth }),
                                       v: SIMD3(corners.map { kept[$0].b2 * projected[$0].inverseDepth }),
                                       triangle: UInt32(index), culling: culling)
            if let piece { pieces.append(piece) }
        }
        return pieces
    }

    /// Records, for every sample of the rows that the triangle covers and no nearer triangle does, which triangle it is and where.
    private static func fill(_ t: ScreenTriangle, rows: Range<Int>, width: Int, into visible: Slab<VisibleSample>) {
        let bounds = t.sampleBounds
        let firstRow = max(bounds.minRow, rows.lowerBound), lastRow = min(bounds.maxRow, rows.upperBound - 1)
        let firstColumn = max(bounds.minColumn, 0), lastColumn = min(bounds.maxColumn, width - 1)
        if firstRow > lastRow || firstColumn > lastColumn { return }
        let inverseArea = 1 / Float(t.area)
        let w = t.inverseDepth, u = t.u, v = t.v
        var rowEdges = t.edges(atSampleX: firstColumn, y: firstRow)
        for row in firstRow...lastRow {
            var edges = rowEdges
            var index = (row - rows.lowerBound) * width + firstColumn
            for _ in firstColumn...lastColumn {
                if edges.value[0] >= edges.threshold[0], edges.value[1] >= edges.threshold[1], edges.value[2] >= edges.threshold[2] {
                    let l = SIMD3<Float>(Float(edges.value[0]), Float(edges.value[1]), Float(edges.value[2])) * inverseArea
                    let depth = simd_dot(l, w)
                    if depth > visible[index].inverseDepth {
                        let scale = 1 / depth
                        visible[index] = VisibleSample(inverseDepth: depth, triangle: t.triangle,
                                                       b1: simd_dot(l, u) * scale, b2: simd_dot(l, v) * scale)
                    }
                }
                edges.value &+= edges.stepX
                index += 1
            }
            rowEdges.value &+= rowEdges.stepY
        }
    }

    /// Shades what is visible and writes the pixels of the rows. Samples of a pixel that show the same
    /// material at nearly the same depth share one evaluation of the shader.
    private static func resolve(_ visible: Slab<VisibleSample>, mesh: TriangleMesh, rows: Range<Int>, frame: FrameBuffer,
                                samples: Int, shade: Shader) {
        let sampleWidth = frame.width * samples
        let count = samples * samples
        var colours = [SIMD4<Float>](repeating: .zero, count: count)
        var shown = [Int](repeating: -1, count: count)
        for row in rows {
            for column in 0..<frame.width {
                var sum = SIMD3<Float>.zero, alphaSum: Float = 0
                var used = 0
                for sy in 0..<samples {
                    for sx in 0..<samples {
                        let sample = visible[((row - rows.lowerBound) * samples + sy) * sampleWidth + column * samples + sx]
                        if sample.triangle == .max { continue }
                        let material = mesh.materials[Int(sample.triangle)]
                        var colour: SIMD4<Float>?
                        for earlier in 0..<used {
                            let other = visible[shown[earlier]]
                            if mesh.materials[Int(other.triangle)] == material,
                               abs(other.inverseDepth - sample.inverseDepth) <= other.inverseDepth * 0.002 {
                                colour = colours[earlier]
                                break
                            }
                        }
                        let result = colour ?? shade(Fragment(triangle: Int(sample.triangle), b1: sample.b1, b2: sample.b2,
                                                              inverseDepth: sample.inverseDepth))
                        colours[used] = result
                        shown[used] = ((row - rows.lowerBound) * samples + sy) * sampleWidth + column * samples + sx
                        used += 1
                        let alpha = min(max(result.w, 0), 1)
                        sum += SIMD3(result.x, result.y, result.z) * alpha
                        alphaSum += alpha
                    }
                }
                frame.pixels[row * frame.width + column] = alphaSum > 0
                    ? pack(sum: sum, alphaSum: alphaSum, of: count, x: column, y: row) : 0
            }
        }
    }

    /// Averages in linear light, then encodes. The colour is divided by its alpha before it is
    /// encoded and multiplied again after, so that an edge pixel has the colour of the surface and not of the dark.
    private static func pack(sum: SIMD3<Float>, alphaSum: Float, of count: Int, x: Int, y: Int) -> UInt32 {
        let alpha = alphaSum / Float(count)
        let straight = sum / alphaSum
        let noise = Float(hash(x, y) & 1023) / 1024 - 0.5
        let alphaByte = Int((alpha * 255).rounded())
        func channel(_ value: Float) -> UInt32 {
            let encoded = encode(value.isNaN ? 0 : min(max(value, 0), 1)) * alpha * 255 + noise
            return UInt32(min(max(Int(encoded.rounded()), 0), alphaByte))
        }
        return UInt32(alphaByte) << 24 | channel(straight.x) << 16 | channel(straight.y) << 8 | channel(straight.z)
    }

    /// A little noise, the same for the same pixel, so that smooth gradients do not show bands.
    private static func hash(_ x: Int, _ y: Int) -> UInt32 {
        var h = UInt32(truncatingIfNeeded: x) &* 0x9E37_79B1 ^ UInt32(truncatingIfNeeded: y) &* 0x85EB_CA6B
        h ^= h >> 15
        h = h &* 0x2C1B_3C6D
        h ^= h >> 12
        return h
    }

    private static let encodingTable: [Float] = (0...4096).map { step in
        let linear = Double(step) / 4096
        return Float(linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055)
    }

    /// Linear light to sRGB, both from 0 to 1.
    static func encode(_ linear: Float) -> Float {
        let position = linear * 4096
        let index = min(Int(position), 4095)
        let fraction = position - Float(index)
        return encodingTable[index] + (encodingTable[index + 1] - encodingTable[index]) * fraction
    }
}

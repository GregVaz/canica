import simd

/// How closed in each vertex of a mesh is, read from a distance field of what surrounds it: darker in
/// the socket of the ball, in the slot of the wheel and in the seams between parts.
enum Occlusion {
    typealias Probes = [(height: Float, weight: Float)]

    /// Heights along the normal, in millimetres, and how much each one counts. Wide: sockets and slots.
    static let broad: Probes = [(0.9, 1), (2.4, 0.8), (5.5, 0.6)]
    /// Narrow: the thin groove around a plate that stands on the body.
    static let seam: Probes = [(0.5, 1), (1.2, 0.8), (2.5, 0.5)]

    /// 1 for a vertex with open space above it, towards 0 where the field comes close to it. Vertices
    /// for which `applies` is false are not measured and stay at 1.
    static func factors(for mesh: MeshData, in field: @escaping Field, probes: Probes = broad,
                        where applies: @escaping @Sendable (Vec3) -> Bool = { _ in true }) -> [Float] {
        let positions = mesh.positions, normals = mesh.normals
        let total = probes.reduce(0) { $0 + $1.weight }
        return Parallel.map(count: positions.count) { index in
            let point = positions[index], normal = normals[index]
            guard applies(point) else { return 1 }
            // Parts that sit on the body start a little above it: measure from where they are.
            let base = field(point)
            var closed: Float = 0
            for probe in probes {
                let open = field(point + normal * probe.height) - base
                closed += probe.weight * min(max(1 - open / probe.height, 0), 1)
            }
            return 1 - min(closed / total * 1.15, 1)
        }
    }
}

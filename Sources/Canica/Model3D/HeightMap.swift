import simd

/// The highest point of the model over each spot of the desk, read from its mesh. It is enough to tell whether
/// the body stands between a point of the mouse and the camera, without keeping the mesh around.
/// A control's own parts are left out, so that its surface never hides its own point.
struct HeightMap: Sendable {
    private static let cell: Float = 1
    private static let origin = Vec2(-70, -16)
    private static let columns = 140, rows = 160
    /// Nothing of the mouse is higher.
    private static let ceiling: Float = 62

    private let heights: [Float]

    init(mesh: TriangleMesh, excluding parts: Set<UInt8> = []) {
        var heights = [Float](repeating: 0, count: Self.columns * Self.rows)
        for triangle in 0..<mesh.triangleCount where mesh.materials[triangle] != ErgoMaterials.desk && !parts.contains(mesh.materials[triangle]) {
            for corner in 0..<3 {
                let point = mesh.positions[Int(mesh.indices[triangle * 3 + corner])]
                if let slot = Self.slot(x: point.x, z: point.z) { heights[slot] = max(heights[slot], point.y) }
            }
        }
        self.heights = heights
    }

    private static func slot(x: Float, z: Float) -> Int? {
        let column = Int(((x - origin.x) / cell).rounded(.down)), row = Int(((z - origin.y) / cell).rounded(.down))
        return column >= 0 && column < columns && row >= 0 && row < rows ? row * columns + column : nil
    }

    /// How far above the model the line from `point` to `eye` passes, in millimetres: the least over its length,
    /// negative when something stands in the way. The first millimetres are skipped, where the line leaves its own surface.
    func clearance(from point: Vec3, towards eye: Vec3) -> Float {
        let direction = simd_normalize(eye - point)
        var least = Float.infinity
        var distance: Float = 2
        while true {
            let here = point + direction * distance
            guard here.y < Self.ceiling, let slot = Self.slot(x: here.x, z: here.z) else { return least }
            least = min(least, here.y - heights[slot])
            distance += Self.cell
        }
    }
}

import CanicaCore

/// Everything the renderer needs to know about the model, in one value.
struct ModelScene: Sendable {
    var mesh: TriangleMesh
    /// Distance from the plates and keys that stand on the body, or nil to draw no seams.
    var seams: Grid2D?
    /// What stands in the way of a line of sight to each control; a control without one is treated as in view.
    var heights: [Control: HeightMap] = [:]

    /// Memory taken, in bytes.
    var byteCount: Int { mesh.byteCount + (seams?.values.count ?? 0) * 4 }
}

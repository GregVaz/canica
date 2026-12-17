import CanicaCore

/// Everything the renderer needs to know about the model, in one value.
struct ModelScene: Sendable {
    var mesh: TriangleMesh
    /// The hairlines drawn into the shading of the body, or nil for none.
    var seams: Seams?
    /// What stands in the way of a line of sight to each control; a control without one is treated as in view.
    var heights: [Control: HeightMap] = [:]

    /// Memory taken, in bytes.
    var byteCount: Int { mesh.byteCount + (seams?.byteCount ?? 0) }
}

import simd

/// Outlines of the MX Ergo traced from photos, in millimetres (see mx-ergo-geometry.md in the plan).
/// x runs to the user's right, y up from the desk, z back from the front edge.
enum ErgoSilhouettes {
    /// Seen from above: (x, z), clockwise from the front.
    static let top: [Vec2] = [
        (0, 0), (22, 11), (37, 27), (47, 53), (45, 72), (37, 94), (22, 115), (2, 132), (-13, 132), (-33, 123),
        (-38, 110), (-39, 97), (-45, 85), (-48, 70), (-46, 42), (-36, 25), (-30, 11), (-25, 4),
    ].map { Vec2($0.0, $0.1) }

    /// Seen from the left: (z, height), the top edge from front to rear, then the bottom edge from rear to front.
    static let side: [Vec2] = [
        (0, 23), (8, 33), (16, 42), (25, 47), (38, 50.5), (52, 53), (65, 54), (76, 53.5), (86, 51.5), (97, 48), (108, 43),
        (117, 37), (124, 31), (130, 24), (133, 20),
        (133, 19), (127, 9), (120, 5), (110, 5.5), (97, 7), (86, 6), (73, 2.5), (59, 0), (46, 1), (32, 5), (17, 8), (8, 15),
    ].map { Vec2($0.0, $0.1) }

    /// Seen from the front: (x, height), clockwise from the top left corner.
    static let front: [Vec2] = [
        (-27, 54.5), (-13, 55), (0, 53), (8, 51), (16, 47), (24, 42), (38, 30), (46, 23), (47, 20), (45, 17), (36, 10.5),
        (20, 2.5), (10, 0), (-27, 0), (-43, 2.5), (-48, 10), (-53, 18), (-47, 24), (-41, 30), (-34, 42), (-29, 51),
    ].map { Vec2($0.0, $0.1) }
}

/// The base body: the three silhouettes made into one solid. The cross-section is the front silhouette, stretched
/// at every z to fill the width the top view allows and the height the side view allows. So the top and the side
/// are right by construction, and the corners between the views are as round as the front silhouette is.
struct Loft: Sendable {
    /// The sharp left edge of the click plates, where the wall below them begins.
    static let plateEdge: Float = -26
    /// The same edge in the front silhouette.
    private static let sectionEdge: Float = -27

    private let plan: Grid2D, profile: Grid2D, section: Grid2D
    private let left: Profile, right: Profile, floor: Profile, ceiling: Profile
    private let sectionBox: (lower: Vec2, upper: Vec2)
    private let wallWidth: Float

    init() {
        let outline = Outline(through: ErgoSilhouettes.top, subdivisions: 6)
        plan = Grid2D(minimum: Vec2(-75, -25), maximum: Vec2(75, 160), step: 0.5) { outline.distance($0) }
        let edges = outline.extents(zRange: -25...160, step: 0.5)
        left = edges.left.smoothed(sigma: 1.5)
        right = edges.right.smoothed(sigma: 1.5)

        // The side silhouette as (height, z), so that its extents at each z are the floor and the ceiling.
        let side = Outline(through: ErgoSilhouettes.side.map { Vec2($0.y, $0.x) }, subdivisions: 5)
        profile = Grid2D(minimum: Vec2(-25, -25), maximum: Vec2(160, 90), step: 0.5) { side.distance(Vec2($0.y, $0.x)) }
        let heights = side.extents(zRange: -25...160, step: 0.5)
        floor = heights.left
        ceiling = heights.right

        let corners = Loft.rounded(ErgoSilhouettes.front, passes: 2)
        let front = Outline(polygon: corners)
        let lower = corners.reduce(Vec2(repeating: .infinity), simd_min), upper = corners.reduce(Vec2(repeating: -.infinity), simd_max)
        sectionBox = (lower, upper)
        section = Grid2D(minimum: lower - 20, maximum: upper + 20, step: 0.3) { front.distance($0) }
        wallWidth = Loft.sectionEdge - lower.x
    }

    /// Cuts every corner of a closed polygon (Chaikin), which rounds it without moving it much.
    static func rounded(_ polygon: [Vec2], passes: Int) -> [Vec2] {
        var current = polygon
        for _ in 0..<passes {
            var next: [Vec2] = []
            for index in current.indices {
                let a = current[index], b = current[(index + 1) % current.count]
                next.append(a * 0.75 + b * 0.25)
                next.append(a * 0.25 + b * 0.75)
            }
            current = next
        }
        return current
    }

    /// The left and right edge of the body, seen from above, at a z.
    func edges(at z: Float) -> (left: Float, right: Float) { (left.value(at: z), right.value(at: z)) }

    /// The lowest and highest point of the body at a z, seen from the side.
    func heights(at z: Float) -> (floor: Float, ceiling: Float) { (floor.value(at: z), ceiling.value(at: z)) }

    /// Signed distance to the three silhouettes combined.
    func field() -> Field {
        { p in
            let outside = plan.value(at: Vec2(p.x, p.z))
            let profileDistance = profile.value(at: Vec2(p.z, p.y))
            let (xl, xr) = edges(at: p.z)
            let (low, high) = heights(at: p.z)
            // The wall under the left edge of the plates keeps its place; what is right of it fills the rest of the width.
            let edge = max(xl, Loft.plateEdge)
            let box = sectionBox
            let leftScale = max(edge - xl, 0.5) / wallWidth
            let rightScale = max(xr - edge, 1) / (box.upper.x - Loft.sectionEdge)
            let sx: Float, u: Float
            if p.x < edge {
                sx = leftScale
                u = Loft.sectionEdge + (p.x - edge) / leftScale
            } else {
                sx = rightScale
                u = Loft.sectionEdge + (p.x - edge) / rightScale
            }
            let sy = max(high - low, 1) / box.upper.y
            let v = (p.y - low) / sy
            // First-order distance in the stretched space: the gradient of the section, scaled the same way.
            let q = Vec2(u, v), h: Float = 0.3
            let gx = (section.value(at: q + Vec2(h, 0)) - section.value(at: q - Vec2(h, 0))) / (2 * h)
            let gy = (section.value(at: q + Vec2(0, h)) - section.value(at: q - Vec2(0, h))) / (2 * h)
            let stretch = ((gx / sx) * (gx / sx) + (gy / sy) * (gy / sy)).squareRoot()
            let inSection = section.value(at: q) / max(stretch, 0.2)
            return SDF.smoothMax(inSection, SDF.smoothMax(outside, profileDistance, 2), 1.5)
        }
    }
}

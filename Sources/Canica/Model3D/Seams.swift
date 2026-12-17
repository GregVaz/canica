import simd

/// The hairlines between the click plates of the real mouse, drawn in the shading of one continuous body:
/// a dark line about 0.6 mm wide with soft edges, and a slight bend of the surface on each side so that it
/// catches light like a groove. They are read from a grid of distances in the top view, so they stay crisp at any zoom.
struct Seams: Sendable {
    /// What the shading does at a point.
    struct Groove {
        /// 1 in the middle of a groove, 0 away from it.
        var darkness: Float
        /// A vector towards the groove, longer where the walls are, for bending the normal.
        var pull: Vec3
    }

    /// Where the lines run, in the top view (x, z), in millimetres.
    static let ergoLines: [[Vec2]] = [
        // The centre line, from the front edge to the wheel.
        [Vec2(0, -12), Vec2(0, 13)],
        // The right and the left edge of the plates, along the tabs on the left.
        [Vec2(24, -12), Vec2(24, 54)],
        [Vec2(-24, -12), Vec2(-24, 54)],
        // The rear edge, a shallow V pointing back to the strip in the middle.
        [Vec2(24, 54), Vec2(3.2, 57)],
        [Vec2(-24, 54), Vec2(-3.2, 57)],
    ]
    /// The dark strip behind the wheel that holds the Easy-Switch button.
    static let ergoStrip = [Vec2(-0.3, 34), Vec2(0.3, 34), Vec2(3.2, 40), Vec2(3.2, 57), Vec2(-3.2, 57), Vec2(-3.2, 40)]
    /// The front gap under the overhanging plates is a line at this height across the nose.
    static let frontGapHeight: Float = 21

    private let distance: Grid2D
    private static let step: Float = 0.25

    init(lines: [[Vec2]] = Seams.ergoLines, strip: [Vec2] = Seams.ergoStrip) {
        let outline = Outline(polygon: strip)
        distance = Grid2D(minimum: Vec2(-48, -16), maximum: Vec2(32, 88), step: Self.step) { p in
            var nearest = max(outline.distance(p), 0)
            for line in lines {
                for index in 0..<line.count - 1 { nearest = min(nearest, Self.distance(from: p, toSegment: line[index], line[index + 1])) }
            }
            return nearest
        }
    }

    private static func distance(from p: Vec2, toSegment a: Vec2, _ b: Vec2) -> Float {
        let edge = b - a
        let t = min(max(simd_dot(p - a, edge) / simd_dot(edge, edge), 0), 1)
        return simd_length(p - (a + edge * t))
    }

    var byteCount: Int { distance.values.count * MemoryLayout<Float>.stride }

    /// The groove at a point of the surface whose normal points up by `upness` (the y of the unit normal).
    func groove(at point: Vec3, upness: Float) -> Groove {
        let q = Vec2(point.x, point.z)
        // A groove of constant width looks narrower from above on a slope: bring the distance back to millimetres on the surface.
        let width = distance.value(at: q) / max(upness, 0.3)
        var darkness = 1 - Self.smoothStep(0.15, 0.45, width)
        var pull = Vec3.zero
        let walls = Self.smoothStep(0.25, 0.55, width) * (1 - Self.smoothStep(0.55, 1.3, width))
        if walls > 0 {
            let h = Self.step
            let gradient = Vec2(distance.value(at: q + Vec2(h, 0)) - distance.value(at: q - Vec2(h, 0)),
                                distance.value(at: q + Vec2(0, h)) - distance.value(at: q - Vec2(0, h)))
            if simd_length(gradient) > 1e-4 {
                let away = simd_normalize(gradient)
                pull = Vec3(-away.x, 0, -away.y) * walls
            }
        }
        // The gap at the front is a line at a height, over the width of the plates and only on the nose.
        let onNose = (1 - Self.smoothStep(23.5, 24.5, abs(point.x))) * (1 - Self.smoothStep(10, 13, point.z))
        if onNose > 0 {
            let across = abs(point.y - Self.frontGapHeight) * 0.7
            darkness = max(darkness, (1 - Self.smoothStep(0.25, 0.75, across)) * onNose)
            let frontWalls = Self.smoothStep(0.4, 0.8, across) * (1 - Self.smoothStep(0.8, 1.6, across)) * onNose
            if frontWalls > simd_length(pull) { pull = Vec3(0, point.y > Self.frontGapHeight ? -1 : 1, 0) * frontWalls }
        }
        return Groove(darkness: darkness, pull: pull)
    }

    private static func smoothStep(_ low: Float, _ high: Float, _ x: Float) -> Float {
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

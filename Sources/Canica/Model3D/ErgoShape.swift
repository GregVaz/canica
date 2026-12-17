import simd

/// The parts of the model that get their own mesh and material.
enum ErgoPart: Hashable, CaseIterable, Sendable {
    case body, leftPlate, rightPlate
    case forwardKey, backKey, precisionKey, easySwitchKey
    case tiltLeftMark, tiltRightMark
    case wheelLeft, wheelRight, rimLeft, rimRight
    case ball
    case greenLight, whiteLight
}

/// The MX Ergo as signed distance fields, in millimetres (x right, y up, z back from the front edge),
/// measured from Logitech's product photos. See mx-ergo-geometry.md in the plan.
struct ErgoShape: Sendable {
    static let ballCenter = Vec3(-37.5, 31, 54)
    static let ballRadius: Float = 17
    static let wheelCenter = Vec3(0, 38.5, 25)
    static let wheelRadius: Float = 12

    private let loft = Loft()
    /// Distance, in the top view, to the nearest click plate.
    private let plateDistance: Grid2D

    init() {
        // Only what lies within a couple of millimetres of a plate matters, so the polygons are walked only there.
        let plates = [ErgoLayout.leftPlate, ErgoLayout.rightPlate].map { ($0.field, $0.padded(by: 3)) }
        plateDistance = Grid2D(minimum: Vec2(-45, -20), maximum: Vec2(45, 70), step: 0.25) { p in
            var nearest: Float = 10
            for (field, box) in plates where p.x >= box.lower.x && p.x <= box.upper.x && p.y >= box.lower.y && p.y <= box.upper.y {
                nearest = min(nearest, field(p))
            }
            return nearest
        }
    }

    // MARK: Body

    /// The solid body, with the ball socket and the wheel slot cut out. With `carvingGaps`, also the dark gap around the
    /// click plates; without, the surface the plates and the keys lie on.
    func body(carvingGaps: Bool = true) -> Field {
        let base = loft.field()
        // A round pocket a little wider than the ball, with a narrower opening, so a lip covers its equator.
        let pocket = SDF.sphere(center: Self.ballCenter, radius: Self.ballRadius + 1.2)
        let opening = SDF.capsule(from: Self.ballCenter, to: Self.ballCenter - Vec3(40, 0, 0), radius: 13.2)
        let slot = SDF.box(center: Vec3(0, 52, Self.wheelCenter.z), half: Vec3(4.4, 20, 11.8), rounding: 1.5)
        // A raised ring around the ball: the socket stands out of the left wall.
        // Its outer face leans like the wall of the front silhouette: out and down, to a ledge under the ball.
        let cylinder = Self.roundedCylinder(axisY: Self.ballCenter.y, axisZ: Self.ballCenter.z, radius: 21.5, from: -53, to: -20, rounding: 4)
        let lean = simd_normalize(Vec2(-33, 24))
        let ring: Field = { p in
            let along = (p.x + 53) * lean.x + (p.y - 18) * lean.y
            return SDF.smoothMax(cylinder(p), along, 3)
        }
        // The thumb rests behind the ball, where the left flank is scooped out below a crest line.
        let scoop = SDF.ellipsoid(center: Vec3(-56, 9, 98), radii: Vec3(26, 21, 25))
        let whole = SDF.smoothSubtract(SDF.smoothUnion(base, ring, k: 7), scoop, k: 7)
        let plates = plateDistance
        let solid: Field
        if carvingGaps {
            solid = { p in
                let d = whole(p)
                let near = plates.value(at: Vec2(p.x, p.z))
                guard near < 2, d > -4 else { return d }
                // The plates sit in a shallow pocket a little wider than they are: a thin dark gap shows around them.
                let carve = max(near - 0.9, -2.8 - d)
                return SDF.smoothMax(d, -carve, 0.4)
            }
        } else {
            solid = whole
        }
        return SDF.smoothSubtract(SDF.smoothSubtract(solid, SDF.union(pocket, opening), k: 1.5), slot, k: 0.6)
    }

    /// A cylinder around an axis along x, with rounded edges.
    static func roundedCylinder(axisY: Float, axisZ: Float, radius: Float, from low: Float, to high: Float, rounding: Float) -> Field {
        { p in
            let radial = simd_length(Vec2(p.y - axisY, p.z - axisZ)) - radius + rounding
            let along = max(low - p.x, p.x - high) + rounding
            return simd_length(Vec2(max(radial, 0), max(along, 0))) + min(max(radial, along), 0) - rounding
        }
    }

    /// The point of the body surface straight above or below (x, z), and the normal there.
    func surface(x: Float, z: Float, in field: Field) -> (point: Vec3, normal: Vec3) {
        var high: Float = 80
        // Walk down until inside, so that a pocket or a slot below the first hit is not mistaken for the surface.
        while high > 0, field(Vec3(x, high - 0.25, z)) > 0 { high -= 0.25 }
        var low = high - 0.25
        for _ in 0..<30 {
            let middle = (high + low) / 2
            if field(Vec3(x, middle, z)) > 0 { high = middle } else { low = middle }
        }
        let point = Vec3(x, (high + low) / 2, z)
        return (point, SDF.normal(of: field, at: point))
    }

    // MARK: Parts that follow the surface

    /// A plate that lies on the body: its surface is the body's, lifted, limited to a region of the top view.
    func plate(on body: @escaping Field, region: Region, lift: Float, thickness: Float = 2.4) -> Field {
        let regionField = region.field
        let lowest = region.lowest
        return { p in
            // The body field is only roughly a distance; dividing by its slope makes the lift and the thickness true millimetres.
            let e: Float = 0.8
            let here = body(p)
            let slope = simd_length(Vec3(body(p + Vec3(e, 0, 0)) - here, body(p + Vec3(0, e, 0)) - here, body(p + Vec3(0, 0, e)) - here)) / e
            let b = here / min(max(slope, 0.4), 2.5)
            // A soft crease along the edge of the plate: a sharp one would make the mesher zigzag along it.
            let outer = SDF.smoothMax(b - lift, regionField(Vec2(p.x, p.z)), 1.3)
            return max(SDF.smoothMax(outer, lowest - p.y, 1.0), -(b + thickness))
        }
    }
}

/// A shape in the top view with the lowest height it covers.
struct Region: Sendable {
    let field: @Sendable (Vec2) -> Float
    let lowest: Float
    let lower: Vec2, upper: Vec2

    init(polygon: [Vec2], rounding: Float = 0, lowest: Float = 0) {
        let rounded = Region.rounded(polygon, radius: rounding)
        let outline = Outline(polygon: rounded)
        field = { outline.distance($0) }
        self.lowest = lowest
        lower = rounded.reduce(Vec2(repeating: .greatestFiniteMagnitude), simd_min)
        upper = rounded.reduce(Vec2(repeating: -.greatestFiniteMagnitude), simd_max)
    }

    /// A rectangle of the given size turned by `angle` around its centre (x width, z length).
    init(center: Vec2, size: Vec2, angle: Float = 0, rounding: Float, lowest: Float = 0) {
        let half = size / 2
        let c = cos(angle), s = sin(angle)
        let corners = [Vec2(-half.x, -half.y), Vec2(half.x, -half.y), Vec2(half.x, half.y), Vec2(-half.x, half.y)]
            .map { center + Vec2($0.x * c - $0.y * s, $0.x * s + $0.y * c) }
        self.init(polygon: corners, rounding: rounding, lowest: lowest)
    }

    /// The same region, cut off at another height.
    func lowered(to height: Float) -> Region { Region(field: field, lowest: height, lower: lower, upper: upper) }

    private init(field: @escaping @Sendable (Vec2) -> Float, lowest: Float, lower: Vec2, upper: Vec2) {
        self.field = field
        self.lowest = lowest
        self.lower = lower
        self.upper = upper
    }

    /// The box of the region, grown by a margin on every side.
    func padded(by margin: Float) -> (lower: Vec2, upper: Vec2) { (lower - margin, upper + margin) }

    /// Replaces every corner with an arc.
    static func rounded(_ corners: [Vec2], radius: Float) -> [Vec2] {
        guard radius > 0 else { return corners }
        var result: [Vec2] = []
        let count = corners.count
        for index in 0..<count {
            let previous = corners[(index + count - 1) % count], corner = corners[index], next = corners[(index + 1) % count]
            let toPrevious = simd_normalize(previous - corner), toNext = simd_normalize(next - corner)
            let inset = min(radius, simd_length(previous - corner) / 2, simd_length(next - corner) / 2)
            let start = corner + toPrevious * inset, end = corner + toNext * inset
            for step in 0...5 {
                let t = Float(step) / 5
                // Quadratic curve with the corner as the control point.
                result.append((1 - t) * (1 - t) * start + 2 * (1 - t) * t * corner + t * t * end)
            }
        }
        return result
    }
}

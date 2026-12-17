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
    static let wheelCenter = Vec3(0, 34.5, 25)
    static let wheelRadius: Float = 12

    private let outlineGrid: Grid2D
    private let heights: Profile
    private let leftEdge: Profile, rightEdge: Profile

    init() {
        let outline = Outline(through: [
            (0, 0), (22, 11), (37, 27), (47, 53), (45, 72), (37, 94), (22, 115), (2, 132), (-13, 132),
            (-33, 123), (-38, 110), (-39, 97), (-42, 85), (-41, 70), (-39, 42), (-35, 25), (-30, 11), (-25, 4),
        ].map { Vec2($0.0, $0.1) })
        outlineGrid = Grid2D(minimum: Vec2(-75, -25), maximum: Vec2(75, 160), step: 0.5) { outline.distance($0) }
        heights = Profile(through: [(-30, 14), (0, 26), (20, 40), (40, 50), (65, 54), (90, 47), (110, 36), (125, 24), (132, 14), (160, 6)])
        let edges = outline.extents(zRange: -25...160, step: 0.5)
        leftEdge = edges.left.smoothed(sigma: 4)
        rightEdge = edges.right.smoothed(sigma: 4)
    }

    // MARK: Body

    /// Height of the top surface at (x, z) and its slope, as a dome that falls to a low skirt at the
    /// outline, steeper on the left, where the thumb rests, than on the right.
    func top(x: Float, z: Float) -> (height: Float, slope: Float) {
        let h = heights.value(at: z)
        let hz = (heights.value(at: z + 1) - heights.value(at: z - 1)) / 2
        let ridge: Float = -6
        let skirt: Float, power: Float, exponent: Float, reach: Float, u: Float
        if x >= ridge {
            reach = max(rightEdge.value(at: z) - ridge, 8)
            u = min((x - ridge) / reach, 0.995)
            (skirt, power, exponent) = (6, 2.3, 0.5)
        } else {
            reach = max(ridge - leftEdge.value(at: z), 8)
            u = min((ridge - x) / reach, 0.97)
            (skirt, power, exponent) = (10, 4.5, 0.3)
        }
        let base = max(1 - pow(u, power), 1e-4)
        let shape = pow(base, exponent)
        let dShape = -exponent * pow(base, exponent - 1) * power * pow(u, power - 1) / reach
        let gz = hz * shape
        let slope = (dShape * (h - skirt) * dShape * (h - skirt) + gz * gz).squareRoot()
        return (skirt + (h - skirt) * shape, min(slope, 8))
    }

    /// The solid body, with the ball socket and the wheel slot cut out.
    func body() -> Field {
        let shape = self
        // A round pocket a little wider than the ball, with a narrower opening, so a lip covers its equator.
        let pocket = SDF.sphere(center: Self.ballCenter, radius: Self.ballRadius + 1.2)
        let opening = SDF.capsule(from: Self.ballCenter, to: Self.ballCenter - Vec3(40, 0, 0), radius: 13.2)
        let dish = SDF.sphere(center: Self.ballCenter + Vec3(-23.5, 0, 0), radius: 31)
        let slot = SDF.box(center: Vec3(0, 52, Self.wheelCenter.z), half: Vec3(4.4, 20, 11.8), rounding: 1.5)
        let solid: Field = { p in
            let outside = shape.outlineGrid.value(at: Vec2(p.x, p.z))
            let surface = shape.top(x: p.x, z: p.z)
            // Dividing by the slope makes this closer to a true distance on steep flanks.
            let top = (p.y - surface.height) / (1 + surface.slope * surface.slope).squareRoot()
            let front = ((26 - p.y) * 0.5 - p.z) * 0.85
            let sides = SDF.smoothMax(outside, top, 5)
            let bottom = SDF.smoothMax(-p.y, front, 3)
            return SDF.smoothMax(sides, bottom, 6)
        }
        return SDF.smoothSubtract(SDF.smoothSubtract(solid, SDF.smoothUnion(SDF.union(pocket, opening), dish, k: 6), k: 1.5), slot, k: 0.6)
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
            let b = body(p)
            // A soft crease along the edge of the plate: a sharp one would make the mesher zigzag along it.
            let outer = SDF.smoothMax(b - lift, regionField(Vec2(p.x, p.z)), 1.3)
            return max(SDF.smoothMax(outer, lowest - p.y, 0.3), -(b + thickness))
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

import simd

typealias Vec3 = SIMD3<Float>
typealias Vec2 = SIMD2<Float>

/// A signed distance field in millimetres: negative inside the shape, positive outside. Only
/// approximately a distance away from the surface, which is all the mesher and the shading need.
typealias Field = @Sendable (Vec3) -> Float

enum SDF {
    // MARK: Primitives

    static func sphere(center: Vec3, radius: Float) -> Field {
        { simd_length($0 - center) - radius }
    }

    static func box(center: Vec3, half: Vec3, rounding: Float = 0) -> Field {
        { point in
            let q = simd_abs(point - center) - half + Vec3(repeating: rounding)
            return simd_length(simd_max(q, .zero)) + min(max(q.x, max(q.y, q.z)), 0) - rounding
        }
    }

    static func capsule(from a: Vec3, to b: Vec3, radius: Float) -> Field {
        { point in
            let pa = point - a, ba = b - a
            let t = min(max(simd_dot(pa, ba) / simd_dot(ba, ba), 0), 1)
            return simd_length(pa - ba * t) - radius
        }
    }

    /// Not an exact distance, but close enough near the surface for blends and meshing.
    static func ellipsoid(center: Vec3, radii: Vec3) -> Field {
        { point in
            let p = point - center
            let k0 = simd_length(p / radii)
            let k1 = simd_length(p / (radii * radii))
            return k1 > 0 ? k0 * (k0 - 1) / k1 : -min(radii.x, min(radii.y, radii.z))
        }
    }

    // MARK: Combination

    static func union(_ a: @escaping Field, _ b: @escaping Field) -> Field { { min(a($0), b($0)) } }
    static func intersection(_ a: @escaping Field, _ b: @escaping Field) -> Field { { max(a($0), b($0)) } }
    static func subtract(_ a: @escaping Field, _ b: @escaping Field) -> Field { { max(a($0), -b($0)) } }

    static func smoothUnion(_ a: @escaping Field, _ b: @escaping Field, k: Float) -> Field {
        { smoothMin(a($0), b($0), k) }
    }

    static func smoothIntersection(_ a: @escaping Field, _ b: @escaping Field, k: Float) -> Field {
        { smoothMax(a($0), b($0), k) }
    }

    static func smoothSubtract(_ a: @escaping Field, _ b: @escaping Field, k: Float) -> Field {
        { smoothMax(a($0), -b($0), k) }
    }

    static func offset(_ field: @escaping Field, by amount: Float) -> Field { { field($0) - amount } }

    // MARK: Smooth blends

    /// Polynomial smooth minimum: the blend reaches at most `k / 4` below the plain minimum.
    static func smoothMin(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }

    static func smoothMax(_ a: Float, _ b: Float, _ k: Float) -> Float {
        -smoothMin(-a, -b, k)
    }

    static func smoothStep(_ low: Float, _ high: Float, _ x: Float) -> Float {
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: Gradient

    /// The unit normal of the surface at a point, from a tetrahedron of samples.
    static func normal(of field: Field, at p: Vec3, epsilon: Float = 0.12) -> Vec3 {
        let k0 = Vec3(1, -1, -1), k1 = Vec3(-1, -1, 1), k2 = Vec3(-1, 1, -1), k3 = Vec3(1, 1, 1)
        let sum = k0 * field(p + k0 * epsilon) + k1 * field(p + k1 * epsilon)
            + k2 * field(p + k2 * epsilon) + k3 * field(p + k3 * epsilon)
        let length = simd_length(sum)
        return length > 0 ? sum / length : Vec3(0, 1, 0)
    }
}

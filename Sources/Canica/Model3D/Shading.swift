import Foundation
import simd

/// How a surface answers light. Colours are in linear light.
struct SurfaceMaterial: Sendable {
    enum Kind: Sendable { case lit, unlit, speckled, deskShadow }

    var kind: Kind = .lit
    var albedo = SIMD3<Float>(repeating: 0.05)
    var roughness: Float = 0.5
    /// Strength of the highlight of non-metals, 0 to 1.
    var specular: Float = 0.5
    /// 0 for paint and rubber, 1 for bare metal, which tints its highlights with the albedo.
    var metallic: Float = 0
    /// How much of the studio the surface reflects, 0 for none.
    var reflection: Float = 0
    var emission = SIMD3<Float>.zero
    /// How much the occlusion baked into the vertices darkens the surface, 0 to 1.
    var occlusion: Float = 1
    /// Drawn with the hairlines between the plates.
    var seams = false
}

/// The light of the studio, fixed to the camera so that the model reads the same from every side.
struct Lighting: Sendable {
    var eye: Vec3
    var keyDirection: Vec3, fillDirection: Vec3, rimDirection: Vec3
    var keyColour: SIMD3<Float>, fillColour: SIMD3<Float>, rimColour: SIMD3<Float>
    var skyColour: SIMD3<Float>, groundColour: SIMD3<Float>
    /// To the camera's right, up and towards the viewer, in the world.
    var cameraRight: Vec3, cameraUp: Vec3, cameraBack: Vec3
    /// Centre of the shadow on the desk (x, z) and its half sizes, in millimetres.
    var shadowCentre: Vec2
    var shadowRadii: Vec2
    var shadowStrength: Float
    var ballCentre: Vec3
    var projection: Projection

    init(projection: Projection, dark: Bool, ballCentre: Vec3, shadowCentre: Vec2, shadowRadii: Vec2) {
        eye = projection.eye
        self.projection = projection
        cameraRight = projection.right
        cameraUp = projection.up
        cameraBack = -projection.forward
        func world(_ x: Float, _ y: Float, _ z: Float) -> Vec3 {
            simd_normalize(projection.right * x + projection.up * y - projection.forward * z)
        }
        keyDirection = world(-0.55, 0.70, 0.55)
        fillDirection = world(0.75, 0.05, 0.50)
        rimDirection = world(0.35, 0.45, -0.85)
        keyColour = SIMD3(1.0, 0.96, 0.90) * 3.0
        fillColour = SIMD3(0.80, 0.90, 1.0) * 0.55
        rimColour = SIMD3(0.85, 0.92, 1.0) * (dark ? 0.9 : 0.6)
        skyColour = SIMD3(0.46, 0.50, 0.56) * 0.30
        groundColour = SIMD3(0.20, 0.19, 0.18) * 0.4
        self.shadowCentre = shadowCentre
        self.shadowRadii = shadowRadii
        shadowStrength = dark ? 0.55 : 0.30
        self.ballCentre = ballCentre
    }
}

enum Shading {
    /// The shader of one picture. It reads the interpolated surface at a fragment and lights it.
    static func shader(mesh: TriangleMesh, materials: [SurfaceMaterial], lighting: Lighting, seams: Seams?, focal: Float) -> Rasterizer.Shader {
        { fragment in
            let i = fragment.triangle * 3
            let i0 = Int(mesh.indices[i]), i1 = Int(mesh.indices[i + 1]), i2 = Int(mesh.indices[i + 2])
            let b1 = fragment.b1, b2 = fragment.b2, b0 = 1 - b1 - b2
            let material = materials[Int(mesh.materials[fragment.triangle])]
            let point = mesh.positions[i0] * b0 + mesh.positions[i1] * b1 + mesh.positions[i2] * b2
            if material.kind == .deskShadow { return deskShadow(at: point, lighting) }
            if material.kind == .unlit { return SIMD4(material.emission, 1) }

            var normal = mesh.normals[i0] * b0 + mesh.normals[i1] * b1 + mesh.normals[i2] * b2
            normal = simd_normalize(normal)
            var groove = 0 as Float
            if material.seams, let seams {
                let found = seams.groove(at: point, upness: normal.y)
                groove = found.darkness
                normal = simd_normalize(normal + found.pull * 0.5)
            }
            let view = simd_normalize(lighting.eye - point)
            // Interpolated normals can turn slightly away at the rim of a curved surface: keep them usable.
            var nv = simd_dot(normal, view)
            if nv < 0.02 {
                normal = simd_normalize(normal + view * (0.02 - nv))
                nv = max(simd_dot(normal, view), 0.02)
            }
            var occlusion: Float = 1
            if !mesh.occlusion.isEmpty {
                occlusion = mesh.occlusion[i0] * b0 + mesh.occlusion[i1] * b1 + mesh.occlusion[i2] * b2
            }
            let footprint = 1 / (fragment.inverseDepth * focal)
            let colour = shade(material, point: point, normal: normal, view: view, nv: nv, occlusion: occlusion,
                               footprint: footprint, lighting)
            return SIMD4(colour * (1 - 0.8 * groove), 1)
        }
    }

    // MARK: Surface

    static func shade(_ material: SurfaceMaterial, point: Vec3, normal: Vec3, view: Vec3, nv: Float, occlusion baked: Float,
                      footprint: Float, _ lighting: Lighting) -> SIMD3<Float> {
        var albedo = material.albedo
        var roughness = material.roughness
        var specular = material.specular
        if material.kind == .speckled {
            let amount = speckle(at: point - lighting.ballCentre, footprint: footprint)
            albedo = albedo + (SIMD3<Float>(0.62, 0.62, 0.64) - albedo) * amount
            roughness = roughness + (0.45 - roughness) * amount
            specular = specular * (1 - 0.5 * amount)
        }

        // Closed-in places are darker, and so is everything at the foot of the mouse, where it meets the desk.
        let contact = 0.62 + 0.38 * smoothStep(0, 6, point.y)
        let occlusion = (1 - material.occlusion * (1 - baked)) * contact
        let diffuseColour = albedo * (1 - material.metallic)
        let f0 = simd_mix(SIMD3(repeating: 0.04 * specular * 2), albedo, SIMD3(repeating: material.metallic))

        var colour = SIMD3<Float>.zero
        let hemisphere = normal.y * 0.5 + 0.5
        let ambient = simd_mix(lighting.groundColour, lighting.skyColour, SIMD3(repeating: hemisphere))
        colour += diffuseColour * ambient * occlusion

        let lights: [(Vec3, SIMD3<Float>, Float)] = [
            (lighting.keyDirection, lighting.keyColour, 0.35), (lighting.fillDirection, lighting.fillColour, 0.3),
        ]
        let softness = max(roughness, 0.45)
        for (direction, light, wrap) in lights {
            let nl = simd_dot(normal, direction)
            // Wrapped, so that the large soft source lights a little past the terminator.
            let lit = max((nl + wrap) / (1 + wrap), 0)
            colour += diffuseColour * light * lit * (0.5 + 0.5 * occlusion)
            if nl > 0 {
                let half = simd_normalize(direction + view)
                let nh = max(simd_dot(normal, half), 0)
                let vh = max(simd_dot(view, half), 0)
                colour += light * (fresnel(f0, vh) * (ggx(nh: nh, nl: nl, nv: nv, roughness: softness) * nl * occlusion))
            }
        }

        // Light from behind that lifts the outline of a dark body off a dark window.
        let flat = max(1 - nv, 0)
        let edge = flat * flat * flat.squareRoot()
        let facing = min(max(simd_dot(normal, lighting.rimDirection) + 0.25, 0), 1)
        colour += lighting.rimColour * (edge * (0.45 + 0.55 * facing) * 0.6 * (0.4 + 0.6 * occlusion))

        if material.reflection > 0 {
            let reflected = normal * (2 * nv) - view
            // Rough surfaces reflect less at a grazing angle than smooth ones.
            let grazing = fresnel(f0, nv) * (1 - 0.6 * roughness)
            colour += studio(towards: reflected, roughness: roughness, lighting) * grazing * (material.reflection * (0.3 + 0.7 * occlusion))
        }
        colour += material.emission
        return tone(colour)
    }

    /// Dark on the desk, fading to nothing, a soft ellipse a little away from the key light.
    private static func deskShadow(at point: Vec3, _ lighting: Lighting) -> SIMD4<Float> {
        let dx = (point.x - lighting.shadowCentre.x) / lighting.shadowRadii.x
        let dz = (point.z - lighting.shadowCentre.y) / lighting.shadowRadii.y
        let r = (dx * dx + dz * dz).squareRoot()
        let falloff = 1 - smoothStep(0.35, 1.0, r)
        return SIMD4(0, 0, 0, lighting.shadowStrength * falloff * falloff * edgeFade(of: point, lighting.projection))
    }

    /// 1 inside the picture, falling to 0 at its border, so a shadow that reaches the border is never cut off.
    private static func edgeFade(of point: Vec3, _ projection: Projection) -> Float {
        let offset = point - projection.eye
        let depth = simd_dot(offset, projection.forward)
        guard depth > projection.near else { return 0 }
        let x = projection.centre.x + simd_dot(offset, projection.right) * projection.focal / depth
        let y = projection.centre.y - simd_dot(offset, projection.up) * projection.focal / depth
        let reach = min(projection.centre.x, projection.centre.y) * 0.25
        let inside = min(min(x, 2 * projection.centre.x - x), min(y, 2 * projection.centre.y - y))
        return smoothStep(0, reach, inside)
    }

    // MARK: Studio

    /// What a glossy surface reflects, for a direction in the world: a dim room with two soft windows.
    static func studio(towards direction: Vec3, roughness: Float, _ lighting: Lighting) -> SIMD3<Float> {
        let x = simd_dot(direction, lighting.cameraRight), y = simd_dot(direction, lighting.cameraUp), z = simd_dot(direction, lighting.cameraBack)
        let ceiling = smoothStep(-0.2, 0.9, direction.y)
        var light = simd_mix(SIMD3<Float>(0.07, 0.07, 0.075), SIMD3<Float>(0.40, 0.42, 0.46), SIMD3(repeating: ceiling))
        // The large window: up and to the left of the viewer, with four panes.
        let blur = 0.14 + roughness * 0.7
        let u = atan2(x, z), v = atan2(y, (x * x + z * z).squareRoot())
        let window = box(u, v, centre: Vec2(-0.62, 0.62), half: Vec2(0.5, 0.38), blur: blur)
        let bars = 1 - 0.55 * max(line(u, centre: -0.62, width: 0.025, blur: blur), line(v, centre: 0.62, width: 0.025, blur: blur))
        light += SIMD3<Float>(1.0, 0.97, 0.92) * (window * bars * 3.0)
        let second = box(u, v, centre: Vec2(0.85, 0.25), half: Vec2(0.14, 0.4), blur: blur)
        light += SIMD3<Float>(0.85, 0.92, 1.0) * (second * 1.6)
        return light
    }

    private static func box(_ u: Float, _ v: Float, centre: Vec2, half: Vec2, blur: Float) -> Float {
        let du = abs(u - centre.x) - half.x, dv = abs(v - centre.y) - half.y
        return (1 - smoothStep(-blur, blur, du)) * (1 - smoothStep(-blur, blur, dv))
    }

    private static func line(_ value: Float, centre: Float, width: Float, blur: Float) -> Float {
        1 - smoothStep(width, width + blur, abs(value - centre))
    }

    // MARK: Speckles

    /// Fine lighter flecks scattered evenly through space and cut by the surface, so that none gather at a pole.
    /// A fleck smaller than a pixel is spread over it and loses strength, so that it does not flicker.
    static func speckle(at point: Vec3, footprint: Float) -> Float {
        let cell: Float = 0.38
        let scaled = point / cell
        let base = scaled.rounded(.down)
        var amount: Float = 0
        for dz in -1...1 {
            for dy in -1...1 {
                for dx in -1...1 {
                    let corner = base + Vec3(Float(dx), Float(dy), Float(dz))
                    let h = hash(corner)
                    if h & 0xFF > 150 { continue }
                    let jitter = Vec3(Float((h >> 8) & 0xFF), Float((h >> 16) & 0xFF), Float((h >> 24) & 0xFF)) / 255 * 0.7 + 0.15
                    let radius = (0.12 + 0.18 * Float((h >> 4) & 0xF) / 15) * cell
                    let spread = max(radius, footprint * 0.7)
                    let distance = simd_length((scaled - corner - jitter) * cell)
                    // A flat cut through a speckle gets less of it as the speckle grows: in proportion to its volume.
                    let strength = (radius * radius * radius) / (spread * spread * spread)
                    amount = max(amount, (1 - smoothStep(spread * 0.4, spread, distance)) * min(strength, 1) * (0.25 + 0.75 * Float(h >> 28) / 15))
                }
            }
        }
        return amount
    }

    private static func hash(_ p: Vec3) -> UInt32 {
        var h = UInt32(bitPattern: Int32(p.x)) &* 0x9E37_79B1 ^ UInt32(bitPattern: Int32(p.y)) &* 0x85EB_CA6B ^ UInt32(bitPattern: Int32(p.z)) &* 0xC2B2_AE35
        h ^= h >> 16
        h = h &* 0x7FEB_352D
        h ^= h >> 15
        h = h &* 0x846C_A68B
        h ^= h >> 16
        return h
    }

    // MARK: Pieces

    private static func fresnel(_ f0: SIMD3<Float>, _ cosine: Float) -> SIMD3<Float> {
        let t = 1 - cosine
        let t2 = t * t
        return f0 + (SIMD3<Float>(repeating: 1) - f0) * (t2 * t2 * t)
    }

    private static func ggx(nh: Float, nl: Float, nv: Float, roughness: Float) -> Float {
        let a = roughness * roughness, a2 = a * a
        let d = nh * nh * (a2 - 1) + 1
        let distribution = a2 / (Float.pi * d * d)
        let gv = nl * (nv * nv * (1 - a2) + a2).squareRoot(), gl = nv * (nl * nl * (1 - a2) + a2).squareRoot()
        return distribution * 0.5 / max(gv + gl, 1e-4)
    }

    static func smoothStep(_ low: Float, _ high: Float, _ x: Float) -> Float {
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// A gentle shoulder: values below 0.6 are untouched, brighter ones bend towards 1 instead of clipping.
    static func tone(_ colour: SIMD3<Float>) -> SIMD3<Float> {
        func shoulder(_ c: Float) -> Float {
            let knee: Float = 0.6
            return c <= knee ? max(c, 0) : knee + (1 - knee) * (1 - exp(-(c - knee) / (1 - knee)))
        }
        return SIMD3(shoulder(colour.x), shoulder(colour.y), shoulder(colour.z))
    }
}

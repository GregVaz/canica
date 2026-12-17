import CanicaCore
import Foundation
import simd

/// Builds the mesh of every part of the MX Ergo. Pure computation: safe to run on any thread.
enum ErgoGeometry {
    /// The mesh of every part, with its occlusion.
    static func generate(voxel: Float = 0.8) -> [ErgoPart: MeshData] {
        var meshes: [ErgoPart: MeshData] = [:]
        build(voxel: voxel) { meshes[$0] = $1 }
        return meshes
    }

    /// The whole model, drawn from the parts as they are made, so that only one is in ordinary memory at a time.
    static func makeScene(voxel: Float = 0.8) -> ModelScene {
        var made: [ErgoPart: TriangleMesh] = [:]
        build(voxel: voxel) { part, data in
            if !data.isEmpty { made[part] = TriangleMesh(parts: [TriangleMesh.Part(data, material: part.materialIndex)]) }
        }
        let ordered = ErgoPart.allCases.compactMap { made[$0] } + [TriangleMesh(parts: [desk()])]
        return ModelScene(mesh: TriangleMesh(joining: ordered), seams: seamGrid())
    }

    /// Makes every part, one after the other, and hands each over as soon as it is done. Each part already
    /// uses every core, and the memory of the last one is reused by the next.
    private static func build(voxel: Float, _ deliver: (ErgoPart, MeshData) -> Void) {
        let shape = ErgoShape()
        let body = shape.body()
        let jobs: [(ErgoPart, @Sendable () -> MeshData)] = [
            (.body, { SurfaceNets.mesh(of: body, lower: Vec3(-62, -1, -8), upper: Vec3(58, 60, 140), voxel: voxel) }),
            (.leftPlate, { shell(shape, body, ErgoLayout.leftPlate, lift: 0.6, voxel: voxel * 0.7) }),
            (.rightPlate, { shell(shape, body, ErgoLayout.rightPlate, lift: 0.6, voxel: voxel * 0.7) }),
            (.forwardKey, { shell(shape, body, ErgoLayout.forwardKey, lift: 0.9, voxel: voxel * 0.5) }),
            (.backKey, { shell(shape, body, ErgoLayout.backKey, lift: 0.9, voxel: voxel * 0.5) }),
            (.precisionKey, { shell(shape, body, ErgoLayout.precisionKey, lift: 0.7, voxel: voxel * 0.5) }),
            (.easySwitchKey, { shell(shape, body, ErgoLayout.easySwitchKey, lift: 1.0, voxel: voxel * 0.5) }),
            (.tiltLeftMark, { shell(shape, body, ErgoLayout.tiltLeftMark, lift: 0.9, voxel: voxel * 0.35) }),
            (.tiltRightMark, { shell(shape, body, ErgoLayout.tiltRightMark, lift: 0.9, voxel: voxel * 0.35) }),
            (.wheelLeft, { Wheel.rubber(side: -1) }),
            (.wheelRight, { Wheel.rubber(side: 1) }),
            (.rimLeft, { Wheel.rim(side: -1) }),
            (.rimRight, { Wheel.rim(side: 1) }),
            (.ball, { Sphere.mesh(center: ErgoShape.ballCenter, radius: ErgoShape.ballRadius, columns: 128, rows: 64) }),
            (.greenLight, { Sphere.mesh(center: ErgoLayout.greenLight, radius: 0.9, columns: 16, rows: 8) }),
            (.whiteLight, { Sphere.mesh(center: ErgoLayout.whiteLight, radius: 0.7, columns: 16, rows: 8) }),
        ]
        for (part, job) in jobs {
            var mesh = job()
            if part != .greenLight, part != .whiteLight, !mesh.isEmpty { mesh.occlusion = Occlusion.factors(for: mesh, in: body) }
            deliver(part, mesh)
        }
    }

    /// The plates and keys that stand on the body.
    private static let seamRegions = [
        ErgoLayout.leftPlate, ErgoLayout.rightPlate, ErgoLayout.forwardKey, ErgoLayout.backKey,
        ErgoLayout.precisionKey, ErgoLayout.easySwitchKey,
    ]

    /// Distance, in the top view, from every plate and key: the shading darkens the body close to it, as a groove.
    /// Read from a grid, the groove stays crisp however coarse the mesh of the body is.
    static func seamGrid() -> Grid2D {
        // Only a thin band around each region matters, so the polygons are only walked near them.
        let reach: Float = 1.5
        let regions = seamRegions.map { ($0.field, $0.padded(by: reach)) }
        return Grid2D(minimum: Vec2(-48, -16), maximum: Vec2(32, 88), step: 0.25) { p in
            var distance = reach
            for (field, box) in regions where p.x >= box.lower.x && p.x <= box.upper.x && p.y >= box.lower.y && p.y <= box.upper.y {
                distance = min(distance, field(p))
            }
            return distance
        }
    }

    /// Parts that are already made, joined in one mesh with the desk the mouse stands on.
    static func scene(from meshes: [ErgoPart: MeshData], seams: Grid2D? = nil) -> ModelScene {
        var parts: [TriangleMesh.Part] = []
        for part in ErgoPart.allCases {
            if let data = meshes[part], !data.isEmpty { parts.append(TriangleMesh.Part(data, material: part.materialIndex)) }
        }
        parts.append(desk())
        return ModelScene(mesh: TriangleMesh(parts: parts), seams: seams)
    }

    /// A flat square just under the mouse, only there to carry the shadow.
    static func desk() -> TriangleMesh.Part {
        let low = Vec3(-120, -0.05, -80), high = Vec3(120, -0.05, 200)
        return TriangleMesh.Part(positions: [low, Vec3(low.x, low.y, high.z), high, Vec3(high.x, low.y, low.z)],
                                 normals: [Vec3](repeating: Vec3(0, 1, 0), count: 4), occlusion: [1, 1, 1, 1],
                                 indices: [0, 1, 2, 0, 2, 3], materials: [ErgoMaterials.desk, ErgoMaterials.desk])
    }

    private static func shell(_ shape: ErgoShape, _ body: @escaping Field, _ region: Region, lift: Float, voxel: Float) -> MeshData {
        let field = shape.plate(on: body, region: region, lift: lift)
        let margin: Float = 1.5
        return SurfaceNets.mesh(of: field,
                                lower: Vec3(region.lower.x - margin, max(region.lowest - 1, -1), region.lower.y - margin),
                                upper: Vec3(region.upper.x + margin, 62, region.upper.y + margin), voxel: voxel)
    }
}

/// Where things are on the mouse, in millimetres.
enum ErgoLayout {
    static let leftPlate = Region(
        polygon: [Vec2(-24, -12), Vec2(-0.3, -12), Vec2(-0.3, 33), Vec2(-3.2, 39), Vec2(-3.2, 58), Vec2(-24, 54)],
        rounding: 1.6, lowest: 14)
    static let rightPlate = Region(
        polygon: [Vec2(0.3, -12), Vec2(24, -12), Vec2(24, 54), Vec2(3.2, 58), Vec2(3.2, 39), Vec2(0.3, 33)],
        rounding: 1.6, lowest: 14)
    static let forwardKey = Region(center: Vec2(-28, 15), size: Vec2(5, 12), angle: 0, rounding: 1.2)
    static let backKey = Region(center: Vec2(-28, 32), size: Vec2(5, 12), angle: 0, rounding: 1.2)
    static let precisionKey = Region(center: Vec2(-33, 71), size: Vec2(4, 15), angle: -0.3, rounding: 1.5)
    static let easySwitchKey = Region(center: Vec2(0, 45), size: Vec2(5, 8), rounding: 2.2)
    static let tiltLeftMark = Region(polygon: [Vec2(-10.4, 25), Vec2(-6.4, 22.8), Vec2(-6.4, 27.2)], rounding: 0.3)
    static let tiltRightMark = Region(polygon: [Vec2(10.4, 25), Vec2(6.4, 27.2), Vec2(6.4, 22.8)], rounding: 0.3)

    static let greenLight = Vec3(0, 53.9, 64)
    static let whiteLight = Vec3(-31, 49.6, 53)

    /// The point on each control where its dot is drawn, and the way the surface faces there.
    static let controlPoints: [Control: (point: Vec3, normal: Vec3)] = [
        .forward: (Vec3(-28.7, 31.7, 14.5), Vec3(-0.75, 0.43, -0.50)),
        .back: (Vec3(-28.4, 44.8, 31.6), Vec3(-0.45, 0.78, -0.43)),
        .wheelClick: (Vec3(0, 46.5, 25), Vec3(0, 0.95, -0.3)),
        .tiltLeft: (Vec3(-8.4, 43.7, 24.5), Vec3(0, 0.87, -0.50)),
        .tiltRight: (Vec3(8.6, 42.0, 24.5), Vec3(0.23, 0.83, -0.51)),
    ]
}

// MARK: Parametric parts

/// A UV sphere, for the ball and the lights.
enum Sphere {
    static func mesh(center: Vec3, radius: Float, columns: Int, rows: Int) -> MeshData {
        var mesh = MeshData()
        for row in 0...rows {
            let phi = Float(row) / Float(rows) * .pi
            for column in 0...columns {
                let theta = Float(column) / Float(columns) * 2 * .pi
                let n = Vec3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
                mesh.positions.append(center + n * radius)
                mesh.normals.append(n)
            }
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let a = UInt32(row * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                mesh.indices.append(contentsOf: [a, b, c, b, d, c])
            }
        }
        return mesh
    }
}

/// The scroll wheel: a ribbed cylinder around the x axis, in two halves that light up separately,
/// with a thin silver rim on each outer end.
enum Wheel {
    static let halfWidth: Float = 3.5
    static let ribs = 44
    static let rimWidth: Float = 0.9

    static func rubber(side: Float) -> MeshData {
        let inner: Float = 0.05, outer = halfWidth - rimWidth
        return lathe(xRange: (inner, outer), side: side, columns: ribs * 5, segments: 6) { x, angle in
            // Crowned across the width, with grooves between the ribs.
            let t = (x - inner) / (outer - inner)
            let crown = 0.35 * (1 - pow(2 * abs(t - 0.5), 2))
            let groove = pow(abs(cos(angle * Float(ribs) / 2)), 0.6)
            return ErgoShape.wheelRadius + crown - 0.55 * (1 - groove)
        }
    }

    static func rim(side: Float) -> MeshData {
        lathe(xRange: (halfWidth - rimWidth, halfWidth), side: side, columns: 96, segments: 2) { x, _ in
            ErgoShape.wheelRadius + 0.25
        }
    }

    /// A surface of revolution about the wheel axis. `radius` gives the radius at an x and an angle.
    private static func lathe(xRange: (Float, Float), side: Float, columns: Int, segments: Int,
                              radius: (Float, Float) -> Float) -> MeshData {
        var mesh = MeshData()
        let centre = ErgoShape.wheelCenter
        func point(_ x: Float, _ angle: Float) -> Vec3 {
            let r = radius(x, angle)
            return centre + Vec3(side * x, r * cos(angle), r * sin(angle))
        }
        for segment in 0...segments {
            let x = xRange.0 + (xRange.1 - xRange.0) * Float(segment) / Float(segments)
            for column in 0...columns {
                let angle = Float(column) / Float(columns) * 2 * .pi
                let p = point(x, angle)
                let dx = point(x + 0.01, angle) - point(x - 0.01, angle)
                let da = point(x, angle + 0.002) - point(x, angle - 0.002)
                var normal = simd_normalize(simd_cross(side * dx, da))
                if simd_dot(normal, p - centre) < 0 { normal = -normal }
                mesh.positions.append(p)
                mesh.normals.append(normal)
            }
        }
        for segment in 0..<segments {
            for column in 0..<columns {
                let a = UInt32(segment * (columns + 1) + column), b = a + 1, c = a + UInt32(columns + 1), d = c + 1
                mesh.indices.append(contentsOf: side > 0 ? [a, b, c, b, d, c] : [a, c, b, b, c, d])
            }
        }
        return mesh
    }
}

import CanicaCore
import Foundation
import simd

/// Builds the mesh of every part of the MX Ergo. Pure computation: safe to run on any thread.
enum ErgoGeometry {
    static func generate(voxel: Float = 0.8) -> [ErgoPart: MeshData] {
        let shape = ErgoShape()
        let body = shape.body()
        let collector = Collector()
        let jobs: [(ErgoPart, @Sendable () -> MeshData)] = [
            (.body, { SurfaceNets.mesh(of: body, lower: Vec3(-62, -1, -8), upper: Vec3(58, 60, 140), voxel: voxel) }),
            (.leftPlate, { shell(shape, body, ErgoLayout.leftPlate, lift: 0.45, voxel: voxel * 0.7) }),
            (.rightPlate, { shell(shape, body, ErgoLayout.rightPlate, lift: 0.45, voxel: voxel * 0.7) }),
            (.forwardKey, { shell(shape, body, ErgoLayout.forwardKey, lift: 0.9, voxel: voxel * 0.5) }),
            (.backKey, { shell(shape, body, ErgoLayout.backKey, lift: 0.9, voxel: voxel * 0.5) }),
            (.precisionKey, { shell(shape, body, ErgoLayout.precisionKey, lift: 0.7, voxel: voxel * 0.5) }),
            (.easySwitchKey, { shell(shape, body, ErgoLayout.easySwitchKey, lift: 1.0, voxel: voxel * 0.5) }),
            (.tiltLeftMark, { shell(shape, body, ErgoLayout.tiltLeftMark, lift: 0.9, voxel: voxel * 0.35) }),
            (.tiltRightMark, { shell(shape, body, ErgoLayout.tiltRightMark, lift: 0.9, voxel: voxel * 0.35) }),
        ]
        DispatchQueue.concurrentPerform(iterations: jobs.count) { index in
            collector.store(jobs[index].1(), for: jobs[index].0)
        }
        var meshes = collector.meshes
        meshes[.wheelLeft] = Wheel.rubber(side: -1)
        meshes[.wheelRight] = Wheel.rubber(side: 1)
        meshes[.rimLeft] = Wheel.rim(side: -1)
        meshes[.rimRight] = Wheel.rim(side: 1)
        meshes[.ball] = Sphere.mesh(center: ErgoShape.ballCenter, radius: ErgoShape.ballRadius, columns: 128, rows: 64)
        meshes[.greenLight] = Sphere.mesh(center: ErgoLayout.greenLight, radius: 0.9, columns: 16, rows: 8)
        meshes[.whiteLight] = Sphere.mesh(center: ErgoLayout.whiteLight, radius: 0.7, columns: 16, rows: 8)
        return meshes
    }

    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [ErgoPart: MeshData] = [:]

        func store(_ mesh: MeshData, for part: ErgoPart) {
            lock.lock()
            stored[part] = mesh
            lock.unlock()
        }

        var meshes: [ErgoPart: MeshData] {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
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
            let v = Float(row) / Float(rows), phi = v * .pi
            for column in 0...columns {
                let u = Float(column) / Float(columns), theta = u * 2 * .pi
                let n = Vec3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta))
                mesh.positions.append(center + n * radius)
                mesh.normals.append(n)
                mesh.uvs.append(Vec2(u, v))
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
                mesh.uvs.append(Vec2(Float(column) / Float(columns), Float(segment) / Float(segments)))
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

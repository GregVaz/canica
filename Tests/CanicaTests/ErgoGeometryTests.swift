import CanicaCore
import simd
import Synchronization
import Testing
@testable import Canica

@Suite struct ErgoGeometryTests {
    private static let meshes = ErgoGeometry.generate()

    @Test func everyPartHasTriangles() {
        for part in ErgoPart.allCases {
            #expect(Self.meshes[part]?.isEmpty == false, "\(part)")
        }
    }

    @Test func meshesAreWellFormed() {
        for (part, mesh) in Self.meshes {
            #expect(mesh.indices.count % 3 == 0, "\(part)")
            #expect(mesh.indices.allSatisfy { Int($0) < mesh.positions.count }, "\(part)")
            #expect(mesh.positions.count == mesh.normals.count, "\(part)")
            #expect(mesh.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }, "\(part)")
            #expect(mesh.normals.allSatisfy { abs(simd_length($0) - 1) < 1e-3 }, "\(part)")
        }
    }

    /// The corners of the box around some parts.
    private func bounds(of parts: [ErgoPart]) -> (low: Vec3, high: Vec3) {
        var low = Vec3(repeating: .infinity), high = Vec3(repeating: -.infinity)
        for part in parts {
            guard let mesh = Self.meshes[part] else { continue }
            low = mesh.positions.reduce(low, simd_min)
            high = mesh.positions.reduce(high, simd_max)
        }
        return (low, high)
    }

    @Test func theBoxAroundTheMouseHasTheSizeOfTheRealOne() {
        // Logitech: 99.8 wide, 132.5 long. The traced side silhouette is 55 high (51.4 on the data sheet, which leaves out the wheel).
        let box = bounds(of: [.body])
        #expect(abs((box.high.x - box.low.x) - 99.8) < 2, "width \(box.high.x - box.low.x)")
        #expect(abs((box.high.z - box.low.z) - 132.5) < 2, "length \(box.high.z - box.low.z)")
        #expect(abs((box.high.y - box.low.y) - 55) < 2, "height \(box.high.y - box.low.y)")
        #expect(abs(box.low.y) < 1)
    }

    @Test func theBodyFollowsTheTracedTopAndSideOutlines() throws {
        let body = try #require(Self.meshes[.body])
        // The right edge seen from above and the top edge seen from the side, as traced, against the mesh.
        func tracedRightEdge(at z: Float) -> Float {
            var best = -Float.infinity
            let outline = ErgoSilhouettes.top
            for index in outline.indices {
                let a = outline[index], b = outline[(index + 1) % outline.count]
                if (a.y - z) * (b.y - z) <= 0, a.y != b.y { best = max(best, a.x + (z - a.y) / (b.y - a.y) * (b.x - a.x)) }
            }
            return best
        }
        func tracedTop(at z: Float) -> Float {
            let side = Array(ErgoSilhouettes.side.prefix(15))
            for index in 0..<side.count - 1 where side[index].x <= z && z <= side[index + 1].x {
                let t = (z - side[index].x) / (side[index + 1].x - side[index].x)
                return side[index].y + t * (side[index + 1].y - side[index].y)
            }
            return 0
        }
        for z in stride(from: Float(20), through: 120, by: 10) {
            let near = body.positions.filter { abs($0.z - z) < 0.6 }
            let right = near.map(\.x).max() ?? 0, top = near.map(\.y).max() ?? 0
            #expect(abs(right - tracedRightEdge(at: z)) < 2.5, "right edge at z \(z): \(right) against \(tracedRightEdge(at: z))")
            #expect(abs(top - tracedTop(at: z)) < 2.5, "top at z \(z): \(top) against \(tracedTop(at: z))")
        }
    }

    @Test func theLeftSideIsHigherThanTheRight() {
        let shape = ErgoShape()
        let body = shape.body()
        let left = shape.surface(x: -15, z: 60, in: body).point.y, right = shape.surface(x: 15, z: 60, in: body).point.y
        #expect(left > right + 4, "left \(left), right \(right)")
        // And the right ends in a low wing.
        #expect(shape.surface(x: 44, z: 60, in: body).point.y < 28)
    }

    @Test func theNoseIsAWedgeWithNothingUnderItsTip() {
        let body = ErgoShape().body()
        #expect(body(Vec3(0, 8, 4)) > 2, "below the tip of the nose")
        #expect(body(Vec3(-18, 26, 6)) < 0, "inside the nose")
        #expect(body(Vec3(0, 10, 30)) < 0, "the underside is solid further back")
    }

    @Test func theThumbRestIsScoopedOutBehindTheBall() {
        let body = ErgoShape().body()
        // The scoop is empty where the flank would be without it, and the crest above it is solid.
        #expect(body(Vec3(-34, 14, 98)) > 0)
        #expect(body(Vec3(-20, 14, 98)) < 0, "but the mouse is there further in")
    }

    @Test func theBallStandsOutOfItsSocket() throws {
        let ball = bounds(of: [.ball])
        #expect(abs((ball.high.x - ball.low.x) - 34) < 0.1)
        let body = try #require(Self.meshes[.body])
        let rim = body.positions.filter { abs($0.y - 31) < 6 && abs($0.z - 54) < 6 }.map(\.x).min() ?? 0
        #expect(ball.low.x < rim - 6, "ball at \(ball.low.x), rim of the socket at \(rim)")
    }

    @Test func theWheelRisesAboutFourMillimetresAboveThePlates() {
        let shape = ErgoShape()
        let top = ErgoShape.wheelCenter.y + ErgoShape.wheelRadius
        let body = shape.body()
        let plates = max(shape.surface(x: -8, z: 25, in: body).point.y, shape.surface(x: 8, z: 25, in: body).point.y)
        #expect(top - plates > 2 && top - plates < 6, "wheel top \(top), plates \(plates)")
    }

    /// How far a point is from the nearest triangle of a mesh (Ericson, Real-Time Collision Detection).
    private func distance(from p: Vec3, to mesh: MeshData) -> Float {
        func closest(_ a: Vec3, _ b: Vec3, _ c: Vec3) -> Vec3 {
            let ab = b - a, ac = c - a, ap = p - a
            let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
            if d1 <= 0, d2 <= 0 { return a }
            let bp = p - b, d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
            if d3 >= 0, d4 <= d3 { return b }
            let vc = d1 * d4 - d3 * d2
            if vc <= 0, d1 >= 0, d3 <= 0 { return a + ab * (d1 / (d1 - d3)) }
            let cp = p - c, d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
            if d6 >= 0, d5 <= d6 { return c }
            let vb = d5 * d2 - d1 * d6
            if vb <= 0, d2 >= 0, d6 <= 0 { return a + ac * (d2 / (d2 - d6)) }
            let va = d3 * d6 - d5 * d4
            if va <= 0, d4 - d3 >= 0, d5 - d6 >= 0 { return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))) }
            let denominator = 1 / (va + vb + vc)
            return a + ab * (vb * denominator) + ac * (vc * denominator)
        }
        var best = Float.infinity
        var index = 0
        while index + 2 < mesh.indices.count {
            let a = mesh.positions[Int(mesh.indices[index])], b = mesh.positions[Int(mesh.indices[index + 1])]
            let c = mesh.positions[Int(mesh.indices[index + 2])]
            best = min(best, simd_length(p - closest(a, b, c)))
            index += 3
        }
        return best
    }

    @Test func everyControlsDotIsOnItsPart() {
        for control in Control.allCases {
            guard let anchor = ErgoLayout.controlPoints[control] else {
                Issue.record("no point for \(control)")
                continue
            }
            let nearest = control.litParts.compactMap { Self.meshes[$0] }.map { distance(from: anchor.point, to: $0) }.min() ?? .infinity
            #expect(nearest < 1.5, "\(control) is \(nearest) mm from its part")
            #expect(abs(simd_length(anchor.normal) - 1) < 0.1, "\(control)")
        }
    }

    @Test func theSolidPartsHaveNoHoles() {
        // Every edge of a closed surface belongs to two triangles.
        for part in [ErgoPart.body, .forwardKey, .backKey, .precisionKey, .easySwitchKey] {
            guard let mesh = Self.meshes[part] else { continue }
            var counts: [UInt64: Int] = [:]
            var index = 0
            while index + 2 < mesh.indices.count {
                for corner in 0..<3 {
                    let a = mesh.indices[index + corner], b = mesh.indices[index + (corner + 1) % 3]
                    counts[UInt64(min(a, b)) << 32 | UInt64(max(a, b)), default: 0] += 1
                }
                index += 3
            }
            let open = counts.values.filter { $0 == 1 }.count
            #expect(open == 0, "\(part) has \(open) edges with one triangle")
        }
    }

    @Test func eachControlLightsAtLeastOnePart() {
        for control in Control.allCases {
            #expect(!control.litParts.isEmpty)
            for part in control.litParts { #expect(Self.meshes[part] != nil) }
        }
    }

    @Test func theTiltsLightTheirOwnHalfOfTheWheel() {
        #expect(Set(Control.tiltLeft.litParts).isDisjoint(with: Control.tiltRight.litParts))
        #expect(Set(Control.wheelClick.litParts).isSuperset(of: Control.tiltLeft.litParts.filter { $0 != .tiltLeftMark }))
    }
}

@Suite struct ErgoGeometryCancellationTests {
    @Test func theGeometryStopsInsideItsLongLoopsWhenAskedTo() {
        let asked = Mutex(0)
        let uncancelled = ErgoGeometry.makeScene(isCancelled: { asked.withLock { $0 += 1; return false } })
        #expect(uncancelled != nil)
        let total = asked.withLock { $0 }
        #expect(total > 300, "it asks inside the loops: \(total)")

        asked.withLock { $0 = 0 }
        let stopped = ErgoGeometry.makeScene(isCancelled: { asked.withLock { $0 += 1; return $0 > 6 } })
        #expect(stopped == nil)
        #expect(asked.withLock { $0 } < 40, "and stops soon after the answer changes")
    }
}

@Suite struct WheelTests {
    /// Every edge of a closed solid is used once in each direction, so nothing of the inside shows through.
    private func isClosed(_ mesh: MeshData) -> Bool {
        func key(_ point: Vec3) -> SIMD3<Int> { SIMD3(Int((point.x * 100).rounded()), Int((point.y * 100).rounded()), Int((point.z * 100).rounded())) }
        struct Edge: Hashable { var from: SIMD3<Int>, to: SIMD3<Int> }
        var count: [Edge: Int] = [:]
        for t in stride(from: 0, to: mesh.indices.count, by: 3) {
            let corners = (0..<3).map { key(mesh.positions[Int(mesh.indices[t + $0])]) }
            for i in 0..<3 where corners[i] != corners[(i + 1) % 3] {
                count[Edge(from: corners[i], to: corners[(i + 1) % 3]), default: 0] += 1
            }
        }
        return count.allSatisfy { edge, times in times == 1 && count[Edge(from: edge.to, to: edge.from)] == 1 }
    }

    @Test func everyPieceOfTheWheelIsAClosedSolid() {
        for side: Float in [-1, 1] {
            #expect(isClosed(Wheel.rubber(side: side)), "rubber \(side)")
            #expect(isClosed(Wheel.rim(side: side)), "rim \(side)")
        }
    }

    @Test func theRibsTurnTheNormalSmoothlyFromOneColumnToTheNext() {
        let rubber = Wheel.rubber(side: 1)
        let columns = Wheel.columns
        var worst: Float = 0
        for column in 0..<columns {
            worst = max(worst, acos(min(simd_dot(rubber.normals[column], rubber.normals[column + 1]), 1)))
        }
        #expect(worst < 0.6, "the normal turns \(worst) rad between two neighbours")
    }
}

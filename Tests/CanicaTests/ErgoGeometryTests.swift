import CanicaCore
import simd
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

    @Test func bodyHasTheSizeOfTheRealMouse() throws {
        let body = try #require(Self.meshes[.body])
        let low = body.positions.reduce(Vec3(repeating: .infinity), simd_min)
        let high = body.positions.reduce(Vec3(repeating: -.infinity), simd_max)
        // Logitech: 132.5 long, 99.8 wide (with the ball), 51.4 high.
        #expect(abs((high.z - low.z) - 132) < 4)
        #expect(abs(low.y) < 1.5)
        #expect(high.y > 50 && high.y < 58)
        #expect(high.x - low.x < 100)
    }

    @Test func ballIsTheRightSphereAndSticksOutOnTheLeft() throws {
        let ball = try #require(Self.meshes[.ball])
        let low = ball.positions.reduce(Vec3(repeating: .infinity), simd_min)
        let high = ball.positions.reduce(Vec3(repeating: -.infinity), simd_max)
        #expect(abs((high.x - low.x) - 34) < 0.1)
        let body = try #require(Self.meshes[.body])
        let bodyLeft = body.positions.map(\.x).min() ?? 0
        #expect(low.x < bodyLeft - 8)
    }

    @Test func controlDotsSitOnTheSurfaceTheyBelongTo() {
        let shape = ErgoShape()
        let body = shape.body()
        for control in Control.allCases {
            guard let anchor = ErgoLayout.controlPoints[control] else {
                Issue.record("no point for \(control)")
                continue
            }
            if control == .wheelClick {
                let toAxis = simd_length(Vec2(anchor.point.y, anchor.point.z) - Vec2(ErgoShape.wheelCenter.y, ErgoShape.wheelCenter.z))
                #expect(abs(toAxis - ErgoShape.wheelRadius) < 1.2)
            } else {
                // Keys are lifted off the body by up to a millimetre.
                #expect(abs(body(anchor.point)) < 1.4, "\(control)")
            }
            #expect(abs(simd_length(anchor.normal) - 1) < 0.1, "\(control)")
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

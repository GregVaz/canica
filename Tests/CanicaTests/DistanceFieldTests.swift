import simd
import Testing
@testable import Canica

@Suite struct DistanceFieldTests {
    @Test func sphereIsNegativeInsidePositiveOutside() {
        let sphere = SDF.sphere(center: Vec3(1, 2, 3), radius: 4)
        #expect(sphere(Vec3(1, 2, 3)) == -4)
        #expect(abs(sphere(Vec3(5, 2, 3))) < 1e-5)
        #expect(sphere(Vec3(10, 2, 3)) == 5)
    }

    @Test func roundedBoxIsAnExactDistanceOnItsFaces() {
        let box = SDF.box(center: .zero, half: Vec3(2, 3, 4), rounding: 0.5)
        #expect(abs(box(Vec3(5, 0, 0)) - 3) < 1e-5)
        #expect(box(.zero) < 0)
    }

    @Test func smoothUnionIsNeverAboveTheUnionAndWithinAQuarterOfK() {
        let a: Float = 0.4, b: Float = 0.7
        let blended = SDF.smoothMin(a, b, 1)
        #expect(blended <= min(a, b))
        #expect(blended >= min(a, b) - 0.25)
        #expect(SDF.smoothMin(0, 5, 1) == 0)
    }

    @Test func subtractionCarvesAHole() {
        let solid = SDF.sphere(center: .zero, radius: 5)
        let hole = SDF.sphere(center: Vec3(5, 0, 0), radius: 2)
        let carved = SDF.subtract(solid, hole)
        #expect(solid(Vec3(4.5, 0, 0)) < 0)
        #expect(carved(Vec3(4.5, 0, 0)) > 0)
        #expect(carved(Vec3(-4.5, 0, 0)) < 0)
    }

    @Test func normalPointsAwayFromTheCentre() {
        let sphere = SDF.sphere(center: .zero, radius: 3)
        let normal = SDF.normal(of: sphere, at: Vec3(0, 3, 0))
        #expect(simd_length(normal - Vec3(0, 1, 0)) < 1e-3)
    }

    @Test func outlineDistanceIsSignedAndExact() {
        let square = Outline(polygon: [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)])
        #expect(abs(square.distance(Vec2(5, 5)) + 5) < 1e-5)
        #expect(abs(square.distance(Vec2(13, 5)) - 3) < 1e-5)
        #expect(abs(square.distance(Vec2(-2, -2)) - Float(8).squareRoot()) < 1e-4)
    }

    @Test func smoothOutlinePassesThroughItsControlPoints() {
        let controls = [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)]
        let outline = Outline(through: controls)
        for control in controls {
            #expect(abs(outline.distance(control)) < 1e-4)
        }
    }

    @Test func outlineExtentsReadTheWidthAtEachDepth() {
        let square = Outline(polygon: [Vec2(-3, 0), Vec2(7, 0), Vec2(7, 10), Vec2(-3, 10)])
        let extents = square.extents(zRange: 2...8, step: 1)
        #expect(extents.left.value(at: 5) == -3)
        #expect(extents.right.value(at: 5) == 7)
    }

    @Test func profileThroughPointsNeverOvershootsThem() {
        let profile = Profile(through: [(0, 0), (1, 10), (2, 10), (3, 0)], step: 0.05)
        for index in 0...60 {
            let value = profile.value(at: Float(index) * 0.05)
            #expect(value >= -1e-4 && value <= 10 + 1e-4)
        }
        #expect(abs(profile.value(at: 1) - 10) < 1e-3)
    }

    @Test func gridMatchesTheFunctionItSamples() {
        let grid = Grid2D(minimum: Vec2(-10, -10), maximum: Vec2(10, 10), step: 0.5) { simd_length($0) - 4 }
        #expect(abs(grid.value(at: Vec2(6, 0)) - 2) < 0.02)
        #expect(abs(grid.value(at: Vec2(0, 0)) + 4) < 0.02)
    }

    @Test func gridKeepsGrowingOutsideItsArea() {
        let grid = Grid2D(minimum: Vec2(0, 0), maximum: Vec2(10, 10), step: 1) { _ in 1 }
        #expect(grid.value(at: Vec2(30, 5)) > grid.value(at: Vec2(15, 5)))
    }

    @Test func roundedRegionCutsItsCorners() {
        let sharp = Region(polygon: [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)])
        let rounded = Region(polygon: [Vec2(0, 0), Vec2(10, 0), Vec2(10, 10), Vec2(0, 10)], rounding: 3)
        #expect(sharp.field(Vec2(0.3, 0.3)) < 0)
        #expect(rounded.field(Vec2(0.3, 0.3)) > 0)
        #expect(rounded.field(Vec2(5, 5)) < 0)
    }
}

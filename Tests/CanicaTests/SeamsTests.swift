import simd
import Testing
@testable import Canica

@Suite struct SeamsTests {
    private static let seams = Seams()

    private func dark(_ x: Float, _ z: Float, y: Float = 40) -> Float { Self.seams.groove(at: Vec3(x, y, z), upness: 1).darkness }

    @Test func theCentreLineIsDarkAndAboutSixTenthsOfAMillimetreWide() {
        #expect(dark(0, 5) > 0.95)
        #expect(dark(0.8, 5) < 0.02, "a millimetre away there is nothing")
        // The width at half darkness.
        var half: Float = 0
        for step in 0..<200 where dark(Float(step) * 0.005, 5) >= 0.5 { half = Float(step) * 0.005 }
        #expect(abs(half * 2 - 0.6) < 0.12, "half-dark width \(half * 2) mm")
    }

    @Test func theEdgesAreSoftAtAnyZoom() {
        var last = dark(0, 5)
        for step in 1...80 {
            let now = dark(Float(step) * 0.01, 5)
            #expect(last - now < 0.2, "a step of 0.01 mm changes the darkness by \(last - now)")
            last = now
        }
    }

    @Test func everySeamOfTheRealMouseIsThere() {
        #expect(dark(0, -5, y: 30) > 0.9, "centre line at the front")
        #expect(dark(24, 20) > 0.9, "right edge")
        #expect(dark(-24, 20) > 0.9, "left edge next to the tabs")
        #expect(dark(12, 54 + 3 * (24 - 12) / (24 - 3.2)) > 0.9, "rear edge, a shallow V")
        #expect(dark(-12, 54 + 3 * (24 - 12) / (24 - 3.2)) > 0.9)
        #expect(dark(0, 48) > 0.99 && dark(2.5, 50) > 0.99, "the strip of the Easy-Switch button is dark across")
        #expect(dark(10, 80) < 0.01 && dark(10, 40) < 0.01, "and the plates between them are plain")
    }

    @Test func theFrontGapIsALineAcrossTheNose() {
        #expect(Self.seams.groove(at: Vec3(10, Seams.frontGapHeight, 3), upness: 0.7).darkness > 0.9)
        #expect(Self.seams.groove(at: Vec3(10, 28, 3), upness: 0.7).darkness < 0.01)
        #expect(Self.seams.groove(at: Vec3(10, Seams.frontGapHeight, 40), upness: 1).darkness < 0.01, "only on the nose")
    }

    @Test func theSurfaceBendsTowardsTheGrooveOnBothSides() {
        let right = Self.seams.groove(at: Vec3(24.8, 40, 20), upness: 1).pull, left = Self.seams.groove(at: Vec3(23.2, 40, 20), upness: 1).pull
        #expect(right.x < -0.3 && left.x > 0.3, "right of the line it leans left, left of it leans right: \(right) \(left)")
        #expect(simd_length(Self.seams.groove(at: Vec3(10, 40, 80), upness: 1).pull) == 0, "no bend away from the lines")
    }

    @Test func aGrooveOnASteepSlopeKeepsItsWidthOnTheSurface() {
        let flat = Self.seams.groove(at: Vec3(0.3, 40, 5), upness: 1).darkness
        let steep = Self.seams.groove(at: Vec3(0.3, 40, 5), upness: 0.4).darkness
        #expect(steep < flat, "seen from above, a groove on a slope is narrower than it is")
    }
}

import CanicaCore
import CoreGraphics
import simd
import Testing
@testable import Canica

@Suite struct ShadingTests {
    private static let accent = CGColor(srgbRed: 0.04, green: 0.56, blue: 0.42, alpha: 1)

    private func lighting(dark: Bool = false) -> Lighting {
        let camera = OrbitCamera.start
        let basis = camera.basis
        let projection = Projection(eye: camera.eye.floats, right: basis.right.floats, up: basis.up.floats, forward: basis.forward.floats,
                                    focal: 1000, centre: Vec2(1000, 1000), near: 20)
        return Lighting(projection: projection, dark: dark, ballCentre: ErgoShape.ballCenter, shadowCentre: Vec2(2, 66), shadowRadii: Vec2(64, 88))
    }

    /// A point on the ball, as seen by a camera that looks at it.
    private func shadeBall(towards normal: Vec3, _ light: Lighting) -> SIMD3<Float> {
        let materials = ErgoMaterials(appearance: .light, accent: Self.accent)
        let point = ErgoShape.ballCenter + normal * ErgoShape.ballRadius
        let view = simd_normalize(light.eye - point)
        return Shading.shade(materials.material(for: .ball, state: .rest), point: point, normal: normal, view: view,
                             nv: max(simd_dot(normal, view), 0.05), occlusion: 1, footprint: 0.15, light)
    }

    @Test func theSpecklesAreSpreadEvenlyOverTheBallAndDoNotGatherAtThePole() {
        // Counts the share of the sphere that is speckled in bands of equal area, from the pole to the equator.
        var generator = SystemRandomNumberGenerator()
        var speckled = [Int](repeating: 0, count: 4), total = [Int](repeating: 0, count: 4)
        for _ in 0..<150_000 {
            // Uniform on the sphere: y uniform in -1...1.
            let y = Float.random(in: -1...1, using: &generator), angle = Float.random(in: 0..<2 * .pi, using: &generator)
            let ring = (1 - y * y).squareRoot()
            let point = Vec3(ring * cos(angle), y, ring * sin(angle)) * ErgoShape.ballRadius
            let band = min(Int(abs(y) * 4), 3)
            total[band] += 1
            if Shading.speckle(at: point, footprint: 0.1) > 0.15 { speckled[band] += 1 }
        }
        let shares = zip(speckled, total).map { Double($0) / Double($1) }
        #expect(shares.allSatisfy { $0 > 0.005 && $0 < 0.2 }, "shares \(shares)")
        let mean = shares.reduce(0, +) / Double(shares.count)
        #expect(shares.allSatisfy { abs($0 - mean) < 0.25 * mean }, "shares \(shares) are not even")
    }

    @Test func theSpecklesAreFineAndVaryInBrightness() {
        var generator = SystemRandomNumberGenerator()
        var strengths: [Float] = [], onTheSurface = 0
        for _ in 0..<60_000 {
            let y = Float.random(in: -1...1, using: &generator), angle = Float.random(in: 0..<2 * .pi, using: &generator)
            let ring = (1 - y * y).squareRoot()
            let amount = Shading.speckle(at: Vec3(ring * cos(angle), y, ring * sin(angle)) * ErgoShape.ballRadius, footprint: 0.02)
            onTheSurface += 1
            if amount > 0.05 { strengths.append(amount) }
        }
        let share = Double(strengths.count) / Double(onTheSurface)
        #expect(share > 0.005 && share < 0.12, "share \(share)")
        // Cut through a fleck, the surface shows a disc well under half a millimetre wide: its darkest and brightest differ.
        #expect((strengths.max() ?? 0) - (strengths.sorted()[strengths.count / 4]) > 0.35, "brightness barely varies")
    }

    @Test func theWindowOnTheBallIsBigAndSoft() {
        let light = lighting()
        // Straight at the middle of the window, and 0.55 rad off in azimuth (the old edge was at 0.36).
        func brightness(_ u: Float) -> Float {
            let v: Float = 0.62
            let direction = light.cameraRight * (sin(u) * cos(v)) + light.cameraUp * sin(v) + light.cameraBack * (cos(u) * cos(v))
            return Shading.studio(towards: simd_normalize(direction), roughness: 0.1, light).x
        }
        #expect(brightness(-0.62 + 0.45) > brightness(-0.62 + 0.9) + 0.5, "the window is bright out to 0.45 rad off its middle")
        let edge = (0..<40).map { brightness(-0.62 + 0.4 + Float($0) * 0.02) }
        let steepest = zip(edge, edge.dropFirst()).map { abs($0 - $1) }.max() ?? 0
        #expect(steepest < 0.45, "the edge falls by \(steepest) in 0.02 rad")
    }

    @Test func aSpeckleSmallerThanAPixelFadesInsteadOfFlickering() {
        var generator = SystemRandomNumberGenerator()
        var sharp = 0.0, spread = 0.0
        var strongest: Float = 0
        for _ in 0..<40_000 {
            let y = Float.random(in: -1...1, using: &generator), angle = Float.random(in: 0..<2 * .pi, using: &generator)
            let ring = (1 - y * y).squareRoot()
            let point = Vec3(ring * cos(angle), y, ring * sin(angle)) * ErgoShape.ballRadius
            sharp += Double(Shading.speckle(at: point, footprint: 0.02))
            let faint = Shading.speckle(at: point, footprint: 0.6)
            spread += Double(faint)
            strongest = max(strongest, faint)
        }
        // The same amount of light, spread thinner.
        #expect(spread > sharp * 0.4 && spread < sharp * 2.5, "\(sharp) sharp, \(spread) spread")
        #expect(strongest < 0.2, "a speckle smaller than a pixel never shows at full strength: \(strongest)")
    }

    @Test func theBallShowsASoftWindowAndNeverAFlatWhiteBlob() {
        let light = lighting()
        var brightest: Float = 0, darkest: Float = 1, sum: Float = 0, nearWhite: Float = 0
        var count: Float = 0
        for column in -12...12 {
            for row in -12...12 {
                let x = Float(column) / 12, y = Float(row) / 12
                guard x * x + y * y < 0.85 else { continue }
                // A sphere seen from the camera: the normal at each point of its disc.
                let basis = (right: light.cameraRight, up: light.cameraUp, back: light.cameraBack)
                let normal = simd_normalize(basis.right * x + basis.up * y + basis.back * (1 - x * x - y * y).squareRoot())
                let value = shadeBall(towards: normal, light)
                let level = (value.x + value.y + value.z) / 3
                brightest = max(brightest, level)
                if level > 0.9 { nearWhite += 1 }
                darkest = min(darkest, level)
                sum += level
                count += 1
            }
        }
        #expect(nearWhite / count < 0.01, "\(nearWhite) of \(count) points are almost white")
        #expect(brightest > darkest + 0.2, "there is a highlight against the grey: \(darkest) to \(brightest)")
        #expect(sum / count < 0.5, "the ball is grey on average, not white: \(sum / count)")
    }

    @Test func theToneCurveLeavesShadowsAloneAndNeverPassesOne() {
        let samples: [Float] = [0, 0.05, 0.3, 0.6, 1, 2, 10, 1000]
        var previous: Float = -1
        for value in samples {
            let out = Shading.tone(SIMD3(repeating: value)).x
            if value <= 0.6 { #expect(abs(out - value) < 1e-6) }
            #expect(out >= previous && out <= 1)
            previous = out
        }
    }

    @Test func aLitPartTakesTheAccentColourAndSelectedIsDimmerThanLit() {
        let materials = ErgoMaterials(appearance: .dark, accent: Self.accent)
        let rest = materials.material(for: .backKey, state: .rest), selected = materials.material(for: .backKey, state: .selected)
        let lit = materials.material(for: .backKey, state: .lit)
        #expect(rest.emission == .zero)
        #expect(simd_length(selected.emission) > 0 && simd_length(selected.emission) < simd_length(lit.emission))
        // The glow is the accent: green stays the strongest channel.
        #expect(lit.emission.y > lit.emission.x && lit.emission.y > lit.emission.z)
        let table = materials.table(lit: [.back], selected: .forward)
        #expect(table[Int(ErgoPart.backKey.materialIndex)].emission == lit.emission)
        #expect(table[Int(ErgoPart.forwardKey.materialIndex)].emission == selected.emission)
        #expect(table[Int(ErgoPart.body.materialIndex)].emission == .zero)
    }

    @Test func theBodyIsLighterInTheDarkAppearanceSoThatItsFormShows() {
        let light = ErgoMaterials(appearance: .light, accent: Self.accent).material(for: .body, state: .rest)
        let dark = ErgoMaterials(appearance: .dark, accent: Self.accent).material(for: .body, state: .rest)
        #expect(dark.albedo.x > light.albedo.x)
    }

    @Test func theShadowOnTheDeskIsSoftAndFadesToNothingAtItsEdge() throws {
        let scene = ErgoGeometry.desk()
        let light = lighting()
        let materials = ErgoMaterials(appearance: .light, accent: Self.accent).table(lit: [], selected: nil)
        let shader = Shading.shader(mesh: TriangleMesh(parts: [scene]), materials: materials, lighting: light, seams: nil, focal: 1000)
        // Fragments on the first triangle of the desk: near the middle of the shadow, and at a corner.
        let centre = shader(Fragment(triangle: 0, b1: 0.013, b2: 0.508, inverseDepth: 0.0025))
        let corner = shader(Fragment(triangle: 0, b1: 0, b2: 0, inverseDepth: 0.0025))
        #expect(centre.w > 0.05 && centre.w < 0.5, "subtle: \(centre.w)")
        #expect(corner.w == 0)
        #expect(centre.x == 0 && centre.y == 0 && centre.z == 0)
    }
}

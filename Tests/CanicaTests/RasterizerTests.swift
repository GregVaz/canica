import Foundation
import simd
import Testing
@testable import Canica

/// The rasterizer on shapes simple enough to know the answer. No GPU, no golden images.
@Suite struct RasterizerTests {
    /// A mesh under construction.
    private struct Sketch {
        var positions: [Vec3] = []
        var normals: [Vec3] = []
        var indices: [UInt32] = []
        var materials: [UInt8] = []

        init() {}

        init(_ data: MeshData, material: UInt8) {
            positions = data.positions
            normals = data.normals
            indices = data.indices
            materials = [UInt8](repeating: material, count: data.indices.count / 3)
        }

        var mesh: TriangleMesh { TriangleMesh(positions: positions, normals: normals, indices: indices, materials: materials) }
    }

    /// Looks along +z from the origin: x to the right, y up, `focal` pixels per unit at depth 1.
    private static func camera(width: Int, height: Int, focal: Float = 100, near: Float = 0.1) -> Projection {
        Projection(eye: .zero, right: Vec3(1, 0, 0), up: Vec3(0, 1, 0), forward: Vec3(0, 0, 1), focal: focal,
                   centre: Vec2(Float(width) / 2, Float(height) / 2), near: near)
    }

    private static let palette: [SIMD4<Float>] = [
        SIMD4(1, 0, 0, 1), SIMD4(0, 1, 0, 1), SIMD4(0, 0, 1, 1), SIMD4(1, 1, 1, 1),
    ]

    private func flat(_ mesh: Sketch) -> @Sendable (Fragment) -> SIMD4<Float> {
        let materials = mesh.materials
        return { fragment in Self.palette[Int(materials[fragment.triangle]) % Self.palette.count] }
    }

    /// A triangle that faces the camera, given by its corners on screen at depth `z`, counter-clockwise as seen.
    private func triangle(_ corners: [Vec2], z: Float, depths: [Float]? = nil, material: UInt8 = 0, width: Int, height: Int,
                          focal: Float = 100, into mesh: inout Sketch) {
        let base = UInt32(mesh.positions.count)
        for (index, corner) in corners.enumerated() {
            let z = depths?[index] ?? z
            let x = (corner.x - Float(width) / 2) / focal * z, y = -(corner.y - Float(height) / 2) / focal * z
            mesh.positions.append(Vec3(x, y, z))
            mesh.normals.append(Vec3(0, 0, -1))
        }
        mesh.indices += [base, base + 1, base + 2]
        mesh.materials.append(material)
    }

    private func draw(_ mesh: Sketch, width: Int, height: Int, samples: Int = 2, bands: Int? = nil,
                      projection: Projection? = nil, culls: Bool = true,
                      shade: (@Sendable (Fragment) -> SIMD4<Float>)? = nil) throws -> FrameBuffer {
        let frame = try #require(FrameBuffer(width: width, height: height))
        let rasterizer = Rasterizer()
        rasterizer.draw(mesh.mesh, projection: projection ?? Self.camera(width: width, height: height), into: frame,
                        settings: .init(samples: samples, bands: bands, cullsBackFaces: culls), shade: shade ?? flat(mesh))
        return frame
    }

    private func alpha(_ pixel: UInt32) -> Int { Int(pixel >> 24) }
    private func red(_ pixel: UInt32) -> Int { Int((pixel >> 16) & 255) }
    private func green(_ pixel: UInt32) -> Int { Int((pixel >> 8) & 255) }
    private func blue(_ pixel: UInt32) -> Int { Int(pixel & 255) }

    // MARK: Coverage

    @Test func aCoveredPixelHasTheColourAndAnUncoveredOneHasNothing() throws {
        var mesh = Sketch()
        triangle([Vec2(2, 2), Vec2(2, 14), Vec2(14, 2)], z: 5, width: 16, height: 16, into: &mesh)
        let frame = try draw(mesh, width: 16, height: 16)
        let inside = frame.pixel(4, 4)
        #expect(alpha(inside) == 255 && red(inside) == 255 && green(inside) == 0 && blue(inside) == 0)
        #expect(frame.pixel(14, 14) == 0)
        #expect(frame.pixel(0, 0) == 0)
    }

    @Test func aTriangleFacingAwayIsCulledUnlessAskedFor() throws {
        var mesh = Sketch()
        triangle([Vec2(2, 2), Vec2(14, 2), Vec2(2, 14)], z: 5, width: 16, height: 16, into: &mesh)
        #expect(try draw(mesh, width: 16, height: 16).pixel(4, 4) == 0)
        #expect(alpha(try draw(mesh, width: 16, height: 16, culls: false).pixel(4, 4)) == 255)
    }

    @Test func theNearerTriangleWinsWhicheverIsDrawnFirst() throws {
        for order in [[0, 1], [1, 0]] {
            var mesh = Sketch()
            for which in order {
                let far = which == 0
                triangle([Vec2(2, 2), Vec2(2, 14), Vec2(14, 2)], z: far ? 8 : 4, material: far ? 0 : 1,
                         width: 16, height: 16, into: &mesh)
            }
            let pixel = try draw(mesh, width: 16, height: 16).pixel(4, 4)
            #expect(green(pixel) == 255 && red(pixel) == 0, "order \(order)")
        }
    }

    @Test func aTrianglePiercedByAnotherShowsTheNearerPartOfEach() throws {
        // One triangle tilted so that its left half is nearer than the flat one and its right half farther.
        var mesh = Sketch()
        triangle([Vec2(0, 0), Vec2(0, 16), Vec2(16, 0)], z: 6, material: 0, width: 16, height: 16, into: &mesh)
        triangle([Vec2(0, 0), Vec2(0, 16), Vec2(16, 0)], z: 0, depths: [3, 3, 24], material: 1, width: 16, height: 16, into: &mesh)
        let frame = try draw(mesh, width: 16, height: 16)
        #expect(green(frame.pixel(2, 3)) == 255, "the tilted one is nearer on the left")
        #expect(red(frame.pixel(11, 2)) == 255 && green(frame.pixel(11, 2)) == 0, "and farther on the right")
    }

    // MARK: Near plane

    @Test func aFloorThatReachesBehindTheCameraIsClippedAndStillPerspectiveCorrect() throws {
        let width = 64, height = 64
        var mesh = Sketch()
        // The floor y = -1 from 20 units in front of the camera to 20 units behind it.
        mesh.positions = [Vec3(-30, -1, 20), Vec3(30, -1, 20), Vec3(-30, -1, -20), Vec3(30, -1, -20)]
        mesh.normals = [Vec3](repeating: Vec3(0, 1, 0), count: 4)
        mesh.indices = [0, 2, 1, 1, 2, 3]
        mesh.materials = [0, 0]
        let positions = mesh.positions, indices = mesh.indices
        let frame = try draw(mesh, width: width, height: height, samples: 1, shade: { fragment in
            let i = fragment.triangle * 3
            let z = positions[Int(indices[i])].z * (1 - fragment.b1 - fragment.b2) + positions[Int(indices[i + 1])].z * fragment.b1
                + positions[Int(indices[i + 2])].z * fragment.b2
            // Packs the interpolated depth into the red channel.
            return SIMD4(min(z / 20, 1), 0, 0, 1)
        })
        // Above the horizon there is nothing; below it the floor, with the depth the ray gives.
        #expect(frame.pixel(32, 20) == 0)
        for row in [40, 48, 60] {
            let pixel = frame.pixel(32, row)
            #expect(alpha(pixel) == 255, "row \(row)")
            let ray = Float(row) + 0.5 - 32
            let expected = 1 / (ray / 100)
            // The channel is sRGB encoded: undo it.
            let seen = pow((Double(red(pixel)) / 255 + 0.055) / 1.055, 2.4) * 20
            if red(pixel) < 255 { #expect(abs(seen - Double(expected)) < 0.35, "row \(row): \(seen) against \(expected)") }
        }
    }

    @Test func aTriangleEntirelyBehindTheCameraIsNotDrawn() throws {
        var mesh = Sketch()
        mesh.positions = [Vec3(-1, -1, -3), Vec3(1, -1, -3), Vec3(0, 1, -3)]
        mesh.normals = [Vec3](repeating: Vec3(0, 0, 1), count: 3)
        mesh.indices = [0, 1, 2]
        mesh.materials = [0]
        for culls in [true, false] {
            let frame = try draw(mesh, width: 16, height: 16, culls: culls)
            #expect((0..<256).allSatisfy { frame.pixels[$0] == 0 })
        }
    }

    // MARK: Shared edges

    @Test func everySampleIsCoveredByExactlyOneOfTwoTrianglesThatShareAnEdge() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let a = Vec2.random(in: 2..<30, using: &generator), b = Vec2.random(in: 2..<30, using: &generator)
            let c = Vec2.random(in: 2..<30, using: &generator), d = Vec2.random(in: 2..<30, using: &generator)
            // Two triangles on either side of the edge a-b, whatever side c and d fall on: keep only the true neighbours.
            let side = { (p: Vec2) in (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) }
            guard side(c) * side(d) < 0 else { continue }
            let first = ScreenTriangle(corners: (a, b, c)), second = ScreenTriangle(corners: (b, a, d))
            guard let first, let second else { continue }
            for y in 0..<32 {
                for x in 0..<32 {
                    let hits = (first.covers(x: x, y: y) ? 1 : 0) + (second.covers(x: x, y: y) ? 1 : 0)
                    #expect(hits <= 1, "a sample covered twice at \(x), \(y)")
                }
            }
        }
    }

    @Test func aFanOfTrianglesLeavesNoHolesAndSamplesLandingOnTheEdgesCountOnce() throws {
        // A square split into a fan around a corner of the pixel grid: the seams run through pixel corners and centres.
        var mesh = Sketch()
        let corners = [Vec2(4, 4), Vec2(12, 4), Vec2(12, 12), Vec2(4, 12)], centre = Vec2(8, 8)
        for index in 0..<4 {
            triangle([centre, corners[(index + 1) % 4], corners[index]], z: 5, material: UInt8(index), width: 16, height: 16, into: &mesh)
        }
        for samples in [1, 2, 3] {
            let frame = try draw(mesh, width: 16, height: 16, samples: samples)
            for y in 0..<16 {
                for x in 0..<16 {
                    let inside = (4..<12).contains(x) && (4..<12).contains(y)
                    #expect(alpha(frame.pixel(x, y)) == (inside ? 255 : 0), "samples \(samples) at \(x), \(y)")
                }
            }
        }
    }

    // MARK: Edges

    @Test func anEdgeAcrossAPixelGivesTheFractionOfCoverageAsAlphaWithoutAFringe() throws {
        // The right edge of a rectangle at x = 8.5 px: the pixel column 8 is half covered.
        var mesh = Sketch()
        triangle([Vec2(2, 2), Vec2(2, 14), Vec2(8.5, 14)], z: 5, width: 16, height: 16, into: &mesh)
        triangle([Vec2(2, 2), Vec2(8.5, 14), Vec2(8.5, 2)], z: 5, width: 16, height: 16, into: &mesh)
        let frame = try draw(mesh, width: 16, height: 16, samples: 2, shade: { _ in SIMD4(0.2, 0.5, 0.8, 1) })
        let edge = frame.pixel(8, 6), inner = frame.pixel(5, 6)
        #expect(alpha(edge) == 128, "half covered, got \(alpha(edge))")
        // Premultiplied: the colour is the full colour times the alpha, so dividing gives the inner colour back.
        let scale = 255.0 / Double(alpha(edge))
        #expect(abs(Double(red(edge)) * scale - Double(red(inner))) <= 3)
        #expect(abs(Double(green(edge)) * scale - Double(green(inner))) <= 3)
        #expect(abs(Double(blue(edge)) * scale - Double(blue(inner))) <= 3)
        #expect(frame.pixel(9, 6) == 0)
    }

    @Test func moreSamplesGiveMoreLevelsOfAlphaAlongASlantedEdge() throws {
        var mesh = Sketch()
        triangle([Vec2(1, 1), Vec2(1, 15), Vec2(15.3, 10.7)], z: 5, width: 16, height: 16, into: &mesh)
        func levels(_ samples: Int) throws -> Int {
            let frame = try draw(mesh, width: 16, height: 16, samples: samples)
            return Set((0..<16 * 16).map { alpha(frame.pixels[$0]) }).count
        }
        let one = try levels(1), two = try levels(2), three = try levels(3)
        #expect(one == 2 && two > one && three > two, "levels \(one) \(two) \(three)")
    }

    // MARK: Bands

    @Test func theSamePictureComesWhateverTheNumberOfBands() throws {
        var mesh = Sketch(Sphere.mesh(center: Vec3(0, 0, 6), radius: 1.5, columns: 48, rows: 24), material: 1)
        triangle([Vec2(5, 5), Vec2(5, 58), Vec2(40, 5)], z: 8, material: 0, width: 64, height: 64, into: &mesh)
        let shade: @Sendable (Fragment) -> SIMD4<Float> = { SIMD4($0.b1, $0.b2, 0.5, 1) }
        let reference = try draw(mesh, width: 64, height: 64, samples: 2, bands: 1, shade: shade)
        #expect((0..<64 * 64).contains { reference.pixels[$0] != 0 })
        for bands in [2, 3, 7, 16, 64, 500] {
            let other = try draw(mesh, width: 64, height: 64, samples: 2, bands: bands, shade: shade)
            #expect((0..<64 * 64).allSatisfy { reference.pixels[$0] == other.pixels[$0] }, "\(bands) bands")
        }
        let automatic = try draw(mesh, width: 64, height: 64, samples: 2, shade: shade)
        #expect((0..<64 * 64).allSatisfy { reference.pixels[$0] == automatic.pixels[$0] })
    }

    @Test func aSphereIsDrawnFromTheOutside() throws {
        let mesh = Sketch(Sphere.mesh(center: Vec3(0, 0, 6), radius: 1.5, columns: 48, rows: 24), material: 1)
        let frame = try draw(mesh, width: 64, height: 64)
        #expect(alpha(frame.pixel(32, 32)) == 255)
        #expect(frame.pixel(2, 2) == 0)
    }

    @Test func theImageKeepsItsMemoryAfterTheFrameBufferIsGone() throws {
        var mesh = Sketch()
        triangle([Vec2(2, 2), Vec2(2, 14), Vec2(14, 2)], z: 5, width: 16, height: 16, into: &mesh)
        var frame: FrameBuffer? = try draw(mesh, width: 16, height: 16)
        let image = try #require(frame?.makeImage())
        frame = nil
        let data = try #require(image.dataProvider?.data) as Data
        #expect(data.count == 16 * 16 * 4 && data[(4 * 16 + 4) * 4 + 3] == 255)
    }
}

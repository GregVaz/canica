import AppKit
import CanicaCore
import simd

/// What the picture shows. Two equal requests give the same picture.
struct RenderRequest: Equatable {
    var camera: OrbitCamera
    /// Size of the picture in pixels.
    var width: Int
    var height: Int
    var lit: Set<Control>
    var selected: Control?
    var appearance: ModelAppearance
    var accent: CGColor
    /// Extra spheres, for tests: a marker at a point of the model.
    var markers: [Vec3] = []
    /// While the model is being turned: a picture with fewer pixels (when the window is large) is
    /// enough, since the next one follows at once. The final picture is drawn when the turning stops.
    var isDraft = false
}

/// Draws the 3D mouse into a picture, only when asked. Nothing runs while nothing changes.
@MainActor final class MouseRenderer {
    private let engine: Engine

    /// Number of pixels above which a draft is drawn smaller.
    nonisolated static let draftPixelBudget = 1_600_000
    /// Samples per pixel along each axis: 3x3 while the picture is small, fewer as it grows, so that a huge stage costs
    /// about what a large one does. A draft always takes 2x2.
    nonisolated static func samples(forPixels pixels: Int, isDraft: Bool) -> Int {
        if isDraft { return 2 }
        return pixels <= 2_700_000 ? 3 : pixels <= 12_000_000 ? 2 : 1
    }

    private init(scene: ModelScene) {
        engine = Engine(scene: scene)
    }

    /// Builds the renderer for a model that is already in one mesh.
    static func make(scene: ModelScene) -> MouseRenderer { MouseRenderer(scene: scene) }

    /// Builds the renderer from the parts of the model.
    static func make(meshes: [ErgoPart: MeshData]) -> MouseRenderer { MouseRenderer(scene: ErgoGeometry.scene(from: meshes)) }

    /// Draws the request and returns the picture, or nil if it could not be drawn. The work runs off the main thread.
    func render(_ request: RenderRequest) async -> CGImage? {
        let engine = engine
        return await Task.detached(priority: .userInitiated) { engine.render(request) }.value
    }

    /// Frees the memory kept between pictures: the next picture asks for it again.
    func releaseTexture() { engine.release() }

    /// Size in bytes of the mesh.
    var meshBytes: Int { engine.meshBytes }

    /// The part that does the drawing, off the main actor. Pictures are drawn one at a time.
    private final class Engine: Sendable {
        let scene: ModelScene
        let rasterizer = Rasterizer()

        init(scene: ModelScene) { self.scene = scene }

        var meshBytes: Int { scene.byteCount }

        func release() { rasterizer.release() }

        func render(_ request: RenderRequest) -> CGImage? {
            var width = request.width, height = request.height
            if request.isDraft, width * height > MouseRenderer.draftPixelBudget {
                let scale = (Double(MouseRenderer.draftPixelBudget) / Double(width * height)).squareRoot()
                width = max(Int((Double(width) * scale).rounded()), 1)
                height = max(Int((Double(height) * scale).rounded()), 1)
            }
            let samples = MouseRenderer.samples(forPixels: width * height, isDraft: request.isDraft)
            guard let frame = FrameBuffer(width: width, height: height) else { return nil }
            let size = CGSize(width: width, height: height)
            let camera = request.camera
            let basis = camera.basis
            let projection = Projection(eye: camera.eye.floats, right: basis.right.floats, up: basis.up.floats, forward: basis.forward.floats,
                                        focal: Float(OrbitCamera.pixelsPerMillimetre(in: size) * OrbitCamera.distance),
                                        centre: Vec2(Float(width) / 2, Float(height) / 2), near: 20)
            var lighting = Lighting(projection: projection, dark: request.appearance == .dark, ballCentre: ErgoShape.ballCenter,
                                    shadowCentre: Vec2(2, 66), shadowRadii: Vec2(64, 88))
            // The shadow falls away from the key light.
            let away = Vec2(-lighting.keyDirection.x, -lighting.keyDirection.z)
            if simd_length(away) > 0.01 { lighting.shadowCentre += simd_normalize(away) * 8 }

            var mesh = scene.mesh
            let table = ErgoMaterials(appearance: request.appearance, accent: request.accent)
                .table(lit: request.lit, selected: request.selected)
            for point in request.markers {
                mesh = mesh.appending(Sphere.mesh(center: point, radius: 2, columns: 16, rows: 8).triangles(material: ErgoMaterials.marker))
            }
            let shader = Shading.shader(mesh: mesh, materials: table, lighting: lighting, seams: scene.seams, focal: projection.focal)
            rasterizer.draw(mesh, projection: projection, into: frame, settings: .init(samples: samples), shade: shader)
            return frame.makeImage()
        }
    }
}

extension SIMD3<Double> {
    var floats: SIMD3<Float> { SIMD3<Float>(Float(x), Float(y), Float(z)) }
}

import AppKit
import CanicaCore
import Metal
import RealityKit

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
    /// Extra entities, for tests: a marker at a point of the model.
    var markers: [Vec3] = []
}

/// Draws the 3D mouse into a picture, only when asked. Nothing runs while nothing changes.
@MainActor final class MouseRenderer {
    enum Failure: Error { case noMetal, noRenderer, noTexture }

    private let device: MTLDevice
    private let renderer: RealityRenderer
    private let scene: ErgoScene
    private let camera = PerspectiveCamera()
    private let markerRoot = Entity()
    private var texture: MTLTexture?
    private var request: RenderRequest?
    private var framesSinceChange = 0

    /// Builds the scene from generated meshes. Call `MouseRenderer.make` instead of `init`.
    private init(meshes: [ErgoPart: MeshData], appearance: ModelAppearance, accent: CGColor) async throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.noMetal }
        self.device = device
        renderer = try RealityRenderer()
        scene = try ErgoScene(meshes: meshes, materials: ErgoMaterials(appearance: appearance, accent: accent))
        renderer.entities.append(scene.root)
        renderer.entities.append(markerRoot)
        renderer.entities.append(camera)
        renderer.activeCamera = camera
        camera.camera.fieldOfViewOrientation = .vertical
        renderer.cameraSettings.colorBackground = .color(CGColor(red: 0, green: 0, blue: 0, alpha: 0))
        renderer.cameraSettings.antialiasing = .multisample4X
        renderer.lighting.resource = try await EnvironmentResource(equirectangular: ModelLighting.environmentImage())

        let key = DirectionalLight()
        key.light.intensity = 4000
        key.look(at: .zero, from: [0.3, 0.6, 0.5], relativeTo: nil)
        renderer.entities.append(key)
        let rim = DirectionalLight()
        rim.light.intensity = 1800
        rim.look(at: .zero, from: [-0.5, 0.2, -0.4], relativeTo: nil)
        renderer.entities.append(rim)
    }

    static func make(meshes: [ErgoPart: MeshData], appearance: ModelAppearance, accent: CGColor) async throws -> MouseRenderer {
        try await MouseRenderer(meshes: meshes, appearance: appearance, accent: accent)
    }

    /// Draws the request and returns the picture, or nil if it could not be drawn.
    func render(_ request: RenderRequest) async -> CGImage? {
        let materials = ErgoMaterials(appearance: request.appearance, accent: request.accent)
        scene.apply(lit: request.lit, selected: request.selected, materials: materials)
        updateMarkers(request.markers)
        place(camera: request)
        guard let texture = texture(width: request.width, height: request.height) else { return nil }

        // The first frames after a change load what the change needs; the last one is the picture.
        let frames = self.request == request ? 1 : 3
        self.request = request
        for _ in 0..<frames {
            let finished = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                do {
                    try renderer.updateAndRender(deltaTime: 1.0 / 60, cameraOutput: .init(.singleProjection(colorTexture: texture)),
                                                 onComplete: { _ in continuation.resume(returning: true) })
                } catch {
                    continuation.resume(returning: false)
                }
            }
            if !finished { return nil }
        }
        return Self.image(from: texture)
    }

    /// Frees the GPU memory of the picture.
    func releaseTexture() {
        texture = nil
        request = nil
    }

    // MARK: Pieces

    private func place(camera request: RenderRequest) {
        let size = CGSize(width: request.width, height: request.height)
        let eye = request.camera.eye, target = OrbitCamera.target
        camera.camera.fieldOfViewInDegrees = Float(OrbitCamera.verticalFieldOfView(in: size) * 180 / .pi)
        camera.camera.near = 0.05
        camera.camera.far = 2
        camera.look(at: SIMD3<Float>(Float(target.x), Float(target.y), Float(target.z)) * 0.001,
                    from: SIMD3<Float>(Float(eye.x), Float(eye.y), Float(eye.z)) * 0.001, relativeTo: nil)
    }

    private func updateMarkers(_ points: [Vec3]) {
        markerRoot.children.removeAll()
        for point in points {
            let marker = ModelEntity(mesh: .generateSphere(radius: 0.002),
                                     materials: [UnlitMaterial(color: NSColor(red: 1, green: 0, blue: 1, alpha: 1))])
            marker.position = point * 0.001
            markerRoot.addChild(marker)
        }
    }

    private func texture(width: Int, height: Int) -> MTLTexture? {
        if let texture, texture.width == width, texture.height == height { return texture }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        texture = device.makeTexture(descriptor: descriptor)
        return texture
    }

    private static func image(from texture: MTLTexture) -> CGImage? {
        let width = texture.width, height = texture.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

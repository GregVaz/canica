import CanicaCore
import CoreGraphics
import Observation

/// Owns the renderer and the last picture of the model. Everything here costs nothing while the
/// window is closed: closing it releases the renderer, its textures and the picture.
@MainActor @Observable final class MouseModelHost {
    static let shared = MouseModelHost()

    /// The newest picture, for the window to show.
    private(set) var image: CGImage?
    /// Changes whenever the window opens, so that its views ask for a picture again.
    private(set) var epoch = 0
    private(set) var isActive = false
    /// True once the model could not be built, for example with no GPU.
    private(set) var isUnavailable = false

    @ObservationIgnored private var meshes: Task<[ErgoPart: MeshData], Never>?
    @ObservationIgnored private var building: Task<MouseRenderer?, Never>?
    @ObservationIgnored private var renderer: MouseRenderer?
    @ObservationIgnored private var pending: RenderRequest?
    @ObservationIgnored private var isRendering = false

    /// Called when the window opens: starts generating the geometry in the background.
    func wake() {
        isActive = true
        epoch += 1
        isUnavailable = false
        _ = geometry()
    }

    /// Called when the window closes: frees the renderer and the picture. The geometry stays, since
    /// generating it again would cost more than the few megabytes it holds.
    func release() {
        isActive = false
        pending = nil
        building?.cancel()
        building = nil
        renderer?.releaseTexture()
        renderer = nil
        image = nil
    }

    /// Asks for a picture. Only the newest request is drawn: while one is in progress the rest collapse into one.
    func request(_ request: RenderRequest) {
        guard isActive, !isUnavailable else { return }
        pending = request
        guard !isRendering else { return }
        isRendering = true
        Task { await drain() }
    }

    private func drain() async {
        defer { isRendering = false }
        while let next = pending {
            pending = nil
            guard let renderer = await currentRenderer(appearance: next.appearance, accent: next.accent) else { return }
            guard isActive else { return }
            if let picture = await renderer.render(next), isActive { image = picture }
        }
    }

    private func geometry() -> Task<[ErgoPart: MeshData], Never> {
        if let meshes { return meshes }
        let task = Task.detached(priority: .userInitiated) { ErgoGeometry.generate() }
        meshes = task
        return task
    }

    private func currentRenderer(appearance: ModelAppearance, accent: CGColor) async -> MouseRenderer? {
        if let renderer { return renderer }
        if building == nil {
            let meshes = geometry()
            building = Task { @MainActor in
                try? await MouseRenderer.make(meshes: await meshes.value, appearance: appearance, accent: accent)
            }
        }
        let made = await building?.value
        building = nil
        guard isActive else { return nil }
        if let made { renderer = made } else { isUnavailable = true }
        return made
    }
}

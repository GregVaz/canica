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

    @ObservationIgnored private var geometry: Task<ModelScene, Never>?
    @ObservationIgnored private var building: Task<MouseRenderer?, Never>?
    @ObservationIgnored private var renderer: MouseRenderer?
    @ObservationIgnored private var pending: RenderRequest?
    /// The epoch of the loop that is drawing, so that a loop left over from a closed window cannot publish.
    @ObservationIgnored private var drainEpoch: Int?

    /// Called when the window opens: starts generating the geometry in the background.
    func wake() {
        isActive = true
        epoch += 1
        _ = scene()
    }

    /// Called when the window closes: frees the renderer, its memory and the picture, and the geometry
    /// with them: generating it again costs about as much as the first time, once per opening.
    func release() {
        isActive = false
        pending = nil
        building?.cancel()
        building = nil
        renderer?.releaseTexture()
        renderer = nil
        geometry?.cancel()
        geometry = nil
        image = nil
        MemoryRelief.trim()
    }

    /// Asks for a picture. Only the newest request is drawn: while one is in progress the rest collapse into one.
    func request(_ request: RenderRequest) {
        guard isActive else { return }
        pending = request
        guard drainEpoch != epoch else { return }
        drainEpoch = epoch
        let current = epoch
        Task { await drain(epoch: current) }
    }

    private func drain(epoch current: Int) async {
        defer { if drainEpoch == current { drainEpoch = nil } }
        while current == epoch, isActive, let next = pending {
            pending = nil
            guard let renderer = await currentRenderer(appearance: next.appearance, accent: next.accent),
                  current == epoch, isActive else { return }
            if let picture = await renderer.render(next), current == epoch, isActive { image = picture }
        }
    }

    private func scene() -> Task<ModelScene, Never> {
        if let geometry { return geometry }
        let task = Task.detached(priority: .userInitiated) {
            let scene = ErgoGeometry.makeScene()
            // Generating leaves tens of megabytes of freed grids in the allocator: hand them back.
            MemoryRelief.trim()
            return scene
        }
        geometry = task
        return task
    }

    private func currentRenderer(appearance: ModelAppearance, accent: CGColor) async -> MouseRenderer? {
        if let renderer { return renderer }
        if building == nil {
            let scene = scene()
            building = Task { @MainActor in MouseRenderer.make(scene: await scene.value) }
        }
        let made = await building?.value
        building = nil
        guard isActive, let made else { return nil }
        if renderer == nil { renderer = made }
        return renderer
    }
}

import CanicaCore
import CoreGraphics
import Observation
import Synchronization

/// What draws the pictures: the renderer, or a stand-in in the tests.
@MainActor protocol PictureMaker: AnyObject {
    func render(_ request: RenderRequest) async -> CGImage?
    func releaseTexture()
}

extension MouseRenderer: PictureMaker {}

/// Owns the renderer and the last picture of the model. Everything here costs nothing while the
/// window is closed: closing it releases the renderer, its textures and the picture.
@MainActor @Observable final class MouseModelHost {
    static let shared = MouseModelHost()

    /// Makes the geometry; gives nil when `isCancelled` says stop.
    typealias Generate = @Sendable (_ isCancelled: @escaping @Sendable () -> Bool) async -> ModelScene?

    /// The newest picture, for the window to show.
    private(set) var image: CGImage?
    /// Changes whenever the window opens, so that its views ask for a picture again.
    private(set) var epoch = 0
    private(set) var isActive = false
    /// False while the window is minimized or fully covered: nothing is drawn, and the newest request is drawn when it is seen again.
    private(set) var isVisible = true

    /// What stands in the way of a line of sight, while the window is open.
    private(set) var heights: [Control: HeightMap] = [:]

    @ObservationIgnored private let generate: Generate
    @ObservationIgnored private let makeRenderer: @MainActor (ModelScene) -> any PictureMaker
    @ObservationIgnored private var renderer: (any PictureMaker)?
    @ObservationIgnored private var pending: RenderRequest?
    /// Makes the geometry and then the renderer. A new one waits for the one before it, which was cancelled, to end.
    @ObservationIgnored private(set) var preparing: Task<Void, Never>?
    /// The loop that draws, if one is running; a closed window's loop ends at its next check.
    @ObservationIgnored private(set) var drawing: Task<Void, Never>?
    @ObservationIgnored private var drawingEpoch: Int?

    init(generate: @escaping Generate = { stop in ErgoGeometry.makeScene(isCancelled: stop) },
         makeRenderer: @escaping @MainActor (ModelScene) -> any PictureMaker = { MouseRenderer.make(scene: $0) }) {
        self.generate = generate
        self.makeRenderer = makeRenderer
    }

    /// Called when the window opens: starts generating the geometry in the background. Does nothing for a window that is already open.
    func wake() {
        guard !isActive else { return }
        isActive = true
        epoch += 1
        let current = epoch, previous = preparing, generate = generate
        preparing = Task(priority: .userInitiated) { @MainActor in
            await previous?.value
            guard !Task.isCancelled else { return }
            let flag = StopFlag()
            let scene = await withTaskCancellationHandler { await generate { flag.isSet } } onCancel: { flag.set() }
            // Generating leaves tens of megabytes of freed grids in the allocator: hand them back.
            MemoryRelief.trim()
            guard let scene, !Task.isCancelled, isActive, epoch == current else { return }
            renderer = makeRenderer(scene)
            heights = scene.heights
        }
    }

    /// Called when the window closes: frees the renderer, its memory and the picture, and the geometry
    /// with them: generating it again costs about as much as the first time, once per opening.
    func release() {
        isActive = false
        pending = nil
        preparing?.cancel()
        renderer?.releaseTexture()
        renderer = nil
        heights = [:]
        image = nil
        MemoryRelief.trim()
    }

    /// The window was minimized, covered or shown again.
    func setVisible(_ visible: Bool) {
        guard visible != isVisible else { return }
        isVisible = visible
        if visible { startDrawing() }
    }

    /// Asks for a picture. Only the newest request is drawn: while one is in progress the rest collapse into one.
    func request(_ request: RenderRequest) {
        guard isActive else { return }
        pending = request
        startDrawing()
    }

    private func startDrawing() {
        guard isActive, isVisible, pending != nil, drawingEpoch != epoch else { return }
        drawingEpoch = epoch
        let current = epoch
        drawing = Task { await draw(epoch: current) }
    }

    private func draw(epoch current: Int) async {
        defer { if drawingEpoch == current { drawingEpoch = nil } }
        while current == epoch, isActive, isVisible {
            await preparing?.value
            guard current == epoch, isActive, isVisible, let renderer, let next = pending else { return }
            pending = nil
            if let picture = await renderer.render(next), current == epoch, isActive { image = picture }
        }
    }
}

/// A flag that long loops on any thread can read to stop.
final class StopFlag: Sendable {
    private let stopped = Mutex(false)
    var isSet: Bool { stopped.withLock { $0 } }
    func set() { stopped.withLock { $0 = true } }
}

import CanicaCore
import CoreGraphics
import Foundation
import Observation

/// The model's view of the user's hand: the camera, turned by dragging and sent home by a double click.
@MainActor @Observable final class StageInput {
    private(set) var camera = OrbitCamera.start
    private(set) var isDragging = false
    private(set) var isGoingHome = false
    /// While true, pictures are drafts: the next one follows at once.
    var isTurning: Bool { isDragging || isGoingHome }

    @ObservationIgnored private var origin: OrbitCamera?
    @ObservationIgnored private var travel: CGFloat = 0
    @ObservationIgnored private var pressStart: TimeInterval?
    @ObservationIgnored private var clicks = StageClicks()
    @ObservationIgnored private(set) var homing: Task<Void, Never>?
    @ObservationIgnored private var homeRun = 0
    @ObservationIgnored private(set) var waiting: Task<Void, Never>?
    @ObservationIgnored private let stepDelay: Duration
    @ObservationIgnored private let clickDelay: Duration
    @ObservationIgnored private let clock: @MainActor () -> TimeInterval

    init(stepDelay: Duration = .milliseconds(14), clickDelay: Duration = .seconds(StageClicks.doubleClickWindow),
         clock: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.stepDelay = stepDelay
        self.clickDelay = clickDelay
        self.clock = clock
    }

    /// The pointer moved while down, `translation` from where it went down.
    func moved(by translation: CGSize) {
        let now = clock()
        pressStart = pressStart ?? now
        travel = max(travel, hypot(translation.width, translation.height))
        guard travel > StageClicks.slop else { return }
        // A drag has begun: a click still waiting for a second one is no longer a click.
        waiting?.cancel()
        clicks = StageClicks()
        stopGoingHome()
        isDragging = true
        var turned = origin ?? camera
        origin = turned
        turned.drag(dx: Double(translation.width), dy: Double(translation.height))
        camera = turned
    }

    /// The pointer went up. `pick` is called with the place of a click that no second click followed.
    func released(at press: CGPoint, pick: @escaping @MainActor (CGPoint) -> Void) {
        let now = clock()
        let verdict = clicks.released(press: press, travel: travel, held: now - (pressStart ?? now), at: now)
        origin = nil
        travel = 0
        pressStart = nil
        isDragging = false
        waiting?.cancel()
        switch verdict {
        case .ignored: break
        case .home: goHome(animated: true)
        case .wait:
            waiting = Task { @MainActor in
                try? await Task.sleep(for: clickDelay)
                guard !Task.isCancelled, let point = clicks.due(at: clock()) else { return }
                pick(point)
            }
        }
    }

    /// Back to the starting view: animated, unless asked not to be.
    func goHome(animated: Bool) {
        stopGoingHome()
        let from = camera, home = OrbitCamera.start
        guard animated else {
            camera = home
            return
        }
        isGoingHome = true
        homeRun += 1
        let run = homeRun
        homing = Task { @MainActor in
            defer { if homeRun == run { isGoingHome = false } }
            let steps = 24
            for step in 1...steps {
                try? await Task.sleep(for: stepDelay)
                if Task.isCancelled { return }
                let t = Double(step) / Double(steps)
                camera = from.turning(to: home, progress: 1 - pow(1 - t, 3))
            }
            camera = home
        }
    }

    /// The view went away: nothing keeps running.
    func stop() {
        stopGoingHome()
        waiting?.cancel()
        clicks = StageClicks()
        origin = nil
        travel = 0
        pressStart = nil
        isDragging = false
    }

    private func stopGoingHome() {
        homing?.cancel()
        homing = nil
        isGoingHome = false
    }
}

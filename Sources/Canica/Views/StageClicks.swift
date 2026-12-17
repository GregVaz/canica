import CoreGraphics
import Foundation

/// Decides what a press on the stage was. A press that moves, or is held, turns the model and picks nothing. A click
/// picks the control under it, but only once no second click follows; a second click goes back to the start and picks nothing.
struct StageClicks {
    /// Movement, in points, beyond which a press is a drag.
    static let slop: CGFloat = 4
    /// A press held longer than this, in seconds, is not a click.
    static let longestPress: TimeInterval = 0.5
    /// How long, in seconds, a click waits for a second one, and how far apart the two may be, in points.
    static let doubleClickWindow: TimeInterval = 0.3
    static let doubleClickDistance: CGFloat = 12

    enum Verdict: Equatable {
        case ignored
        /// A first click: pick at this place unless `pending` is cleared by a second click within the window.
        case wait
        case home
    }

    private var first: (point: CGPoint, time: TimeInterval)?

    /// A press ended: where it began, how far it moved while down, how long it lasted, and when it ended.
    mutating func released(press: CGPoint, travel: CGFloat, held: TimeInterval, at time: TimeInterval) -> Verdict {
        guard travel <= Self.slop, held <= Self.longestPress else {
            first = nil
            return .ignored
        }
        if let earlier = first, time - earlier.time <= Self.doubleClickWindow,
           hypot(press.x - earlier.point.x, press.y - earlier.point.y) <= Self.doubleClickDistance {
            first = nil
            return .home
        }
        first = (press, time)
        return .wait
    }

    /// The place to pick, once the window for a second click is over; nil before that, or when a second click came.
    mutating func due(at time: TimeInterval) -> CGPoint? {
        guard let earlier = first, time - earlier.time >= Self.doubleClickWindow else { return nil }
        first = nil
        return earlier.point
    }
}

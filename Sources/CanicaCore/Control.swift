import Foundation

public enum Control: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable {
    case wheelClick, back, forward, tiltLeft, tiltRight

    /// The control behind a macOS "other mouse" button number, or nil for buttons Canica ignores.
    init?(button: Int) {
        switch button {
        case 2: self = .wheelClick
        case 3: self = .back
        case 4: self = .forward
        default: return nil
        }
    }

    /// The direction of the wheel tilt for a horizontal scroll delta read from the device, before
    /// natural scrolling. The sign is still to be confirmed on the real mouse: change it only here.
    init?(horizontalScroll delta: Double) {
        if delta < 0 {
            self = .tiltRight
        } else if delta > 0 {
            self = .tiltLeft
        } else {
            return nil
        }
    }
}

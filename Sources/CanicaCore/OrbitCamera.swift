import CoreGraphics
import Foundation
import simd

/// A camera that turns around the mouse. Model coordinates are millimetres: x to the user's right,
/// y up from the desk, z backwards from the front edge of the mouse.
public struct OrbitCamera: Equatable, Sendable {
    /// Turn around the vertical axis. Zero looks from behind; positive moves the camera to the left.
    public var yaw: Double
    /// Elevation above the desk plane, in radians.
    public var pitch: Double

    static let radiansPerPoint = 0.008
    static let pitchLimits = 0.1...1.45

    /// The point the camera looks at, near the middle of the mouse.
    public static let target = SIMD3<Double>(-2, 26, 62)
    public static let distance = 430.0
    /// The region of the target plane, in millimetres, that always fits the view.
    public static let fitSize = CGSize(width: 150, height: 139)

    public init(yaw: Double, pitch: Double) {
        self.yaw = yaw
        self.pitch = pitch
    }

    /// The user's own view of the mouse on the desk: from behind and above, a little to the left.
    public static let start = OrbitCamera(yaw: 0.4, pitch: 0.95)

    /// Dragging right turns the model as if it were pushed by a finger; dragging down shows more of its top.
    public mutating func drag(dx: Double, dy: Double) {
        yaw += dx * Self.radiansPerPoint
        pitch = min(max(pitch + dy * Self.radiansPerPoint, Self.pitchLimits.lowerBound), Self.pitchLimits.upperBound)
    }

    /// A camera part of the way to another one, turning the short way round. Progress runs from 0 to 1.
    public func turning(to other: OrbitCamera, progress: Double) -> OrbitCamera {
        var distance = (other.yaw - yaw).truncatingRemainder(dividingBy: 2 * .pi)
        if distance > .pi { distance -= 2 * .pi }
        if distance < -.pi { distance += 2 * .pi }
        return OrbitCamera(yaw: yaw + distance * progress, pitch: pitch + (other.pitch - pitch) * progress)
    }

    // MARK: Projection

    public var eye: SIMD3<Double> {
        let horizontal = Self.distance * cos(pitch)
        return Self.target + SIMD3(-sin(yaw) * horizontal, Self.distance * sin(pitch), cos(yaw) * horizontal)
    }

    /// The unit vectors of the camera: to the right, up and forward.
    public var basis: (right: SIMD3<Double>, up: SIMD3<Double>, forward: SIMD3<Double>) {
        let forward = simd_normalize(Self.target - eye)
        let right = simd_normalize(simd_cross(forward, SIMD3(0, 1, 0)))
        return (right, simd_cross(right, forward), forward)
    }

    /// Pixels per millimetre on the target plane. The mouse keeps this size however the camera turns.
    public static func pixelsPerMillimetre(in size: CGSize) -> Double {
        min(Double(size.width) / Double(fitSize.width), Double(size.height) / Double(fitSize.height))
    }

    /// The vertical field of view that gives `pixelsPerMillimetre` for a view of this size, in radians.
    public static func verticalFieldOfView(in size: CGSize) -> Double {
        2 * atan(Double(size.height) / 2 / (pixelsPerMillimetre(in: size) * distance))
    }

    /// Where a point of the model lands in a view of this size, with the origin at the top left.
    public func project(_ point: SIMD3<Double>, in size: CGSize) -> CGPoint {
        let basis = basis
        let offset = point - eye
        let depth = simd_dot(offset, basis.forward)
        let focal = Self.pixelsPerMillimetre(in: size) * Self.distance
        return CGPoint(x: Double(size.width) / 2 + simd_dot(offset, basis.right) * focal / depth,
                       y: Double(size.height) / 2 - simd_dot(offset, basis.up) * focal / depth)
    }

    /// How much a surface faces the camera: 1 straight at it, 0 edge on, negative when facing away.
    public func facing(normal: SIMD3<Double>, at point: SIMD3<Double>) -> Double {
        simd_dot(simd_normalize(normal), simd_normalize(eye - point))
    }
}

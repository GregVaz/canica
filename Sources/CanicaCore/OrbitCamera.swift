public struct OrbitCamera: Equatable, Sendable {
    public var yaw: Double
    public var pitch: Double

    static let radiansPerPoint = 0.008
    static let pitchLimits = 0.1...1.45

    public init(yaw: Double, pitch: Double) {
        self.yaw = yaw
        self.pitch = pitch
    }

    public static let start = OrbitCamera(yaw: 0.6, pitch: 0.6)

    public mutating func drag(dx: Double, dy: Double) {
        yaw += dx * Self.radiansPerPoint
        pitch = min(max(pitch + dy * Self.radiansPerPoint, Self.pitchLimits.lowerBound), Self.pitchLimits.upperBound)
    }
}

import AppKit
import CoreGraphics
import RealityKit

/// The studio the mouse is lit in: a picture of soft boxes that RealityKit uses as image based light,
/// which is what gives the ball and the silver rims something to reflect.
enum ModelLighting {
    static func environmentImage() -> CGImage {
        let width = 1024, height = 512
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Top of the picture is the sky: a dim floor, a brighter ceiling.
        let gradient = CGGradient(colorsSpace: space, colors: [
            CGColor(gray: 0.10, alpha: 1), CGColor(gray: 0.30, alpha: 1), CGColor(gray: 0.55, alpha: 1),
        ] as CFArray, locations: [0, 0.5, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: CGFloat(height)), options: [])
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ level: CGFloat) {
            context.setFillColor(CGColor(gray: level, alpha: 1))
            context.fill(CGRect(x: x, y: y, width: w, height: h))
        }
        box(80, 330, 200, 120, 1.0)    // large key box up and to one side
        box(560, 300, 260, 140, 0.95)  // second box on the other side
        box(380, 440, 260, 60, 1.0)    // ceiling strip
        box(0, 200, 1024, 14, 0.45)    // horizon line, for the long highlights on curved parts
        return context.makeImage()!
    }

    /// The ball: dark glass-like grey with fine lighter speckles, as an equirectangular picture.
    static func speckleImage() -> CGImage {
        let width = 1024, height = 512
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.34, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // A fixed seed: the ball must look the same on every launch.
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) & 0xFFFFFF) / CGFloat(0xFFFFFF)
        }
        for _ in 0..<9000 {
            let size = 1 + next() * 2.2
            context.setFillColor(CGColor(gray: 0.55 + next() * 0.45, alpha: 0.35 + next() * 0.6))
            // Fewer dots near the poles, where the picture is squeezed.
            let y = next() * CGFloat(height)
            context.fillEllipse(in: CGRect(x: next() * CGFloat(width), y: y, width: size * 1.6, height: size * (0.4 + 0.6 * sin(.pi * y / CGFloat(height)))))
        }
        return context.makeImage()!
    }
}

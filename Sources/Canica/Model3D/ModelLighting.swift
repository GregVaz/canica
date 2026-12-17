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
}

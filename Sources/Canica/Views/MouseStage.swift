import CanicaCore
import SwiftUI

/// The centre of the window: the mouse and one dot per control. Task 4 replaces the drawing with a
/// 3D model and keeps this interface: it reports where each control is drawn through `ControlAnchors`.
struct MouseStage: View {
    let mouse: MouseModel
    let litControls: Set<Control>
    let selectedControl: Control?
    let onSelect: (Control) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Millimetres from the MX Ergo photos: x to the right of the click-button seam, z back from the front edge.
    private static let outline: [CGPoint] = [
        (0, 0), (22, 11), (37, 27), (47, 53), (45, 72), (37, 94), (22, 115), (2, 132), (-13, 132),
        (-33, 123), (-38, 110), (-39, 97), (-45, 85), (-48, 70), (-46, 42), (-36, 25), (-30, 11), (-25, 4),
    ].map { CGPoint(x: $0.0, y: $0.1) }
    private static let bounds = CGRect(x: -48, y: 0, width: 95, height: 132)

    private static let dots: [Control: CGPoint] = [
        .forward: CGPoint(x: -31, y: 14), .back: CGPoint(x: -31, y: 33),
        .tiltLeft: CGPoint(x: -11, y: 17), .wheelClick: CGPoint(x: 0, y: 28), .tiltRight: CGPoint(x: 11, y: 39),
    ]

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / Self.bounds.width, proxy.size.height / Self.bounds.height)
            let origin = CGPoint(x: (proxy.size.width - Self.bounds.width * scale) / 2,
                                 y: (proxy.size.height - Self.bounds.height * scale) / 2)
            let point = { (mm: CGPoint) in
                CGPoint(x: origin.x + (mm.x - Self.bounds.minX) * scale, y: origin.y + (mm.y - Self.bounds.minY) * scale)
            }
            ZStack(alignment: .topLeading) {
                outlinePath(point).fill(.quaternary.opacity(0.5))
                outlinePath(point).stroke(.secondary.opacity(0.7), lineWidth: 1.5)
                ForEach(mouse.controls, id: \.self) { control in
                    if let mm = Self.dots[control] {
                        ControlDot(control: control, isLit: litControls.contains(control),
                                   isSelected: selectedControl == control, reduceMotion: reduceMotion,
                                   onSelect: { onSelect(control) })
                            .position(point(mm))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func outlinePath(_ point: (CGPoint) -> CGPoint) -> Path {
        let points = Self.outline.map(point)
        var path = Path()
        let count = points.count
        // Rounded corners: curve through the middle of every edge, with each vertex as the control point.
        path.move(to: mid(points[count - 1], points[0]))
        for index in 0..<count {
            path.addQuadCurve(to: mid(points[index], points[(index + 1) % count]), control: points[index])
        }
        path.closeSubpath()
        return path
    }

    private func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}

private struct ControlDot: View {
    let control: Control
    let isLit: Bool
    let isSelected: Bool
    let reduceMotion: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            ZStack {
                Circle()
                    .fill(isLit ? Color.marble : Color(nsColor: .windowBackgroundColor))
                    .overlay(Circle().stroke(isLit || isSelected ? Color.marble : Color.secondary, lineWidth: 1.5))
                    // A lit dot also grows: color is never the only signal.
                    .frame(width: isLit ? 16 : 10, height: isLit ? 16 : 10)
            }
            .frame(width: 28, height: 28)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isLit)
        .anchorPreference(key: ControlAnchors.self, value: .center) { [control: .init(dot: $0)] }
    }
}

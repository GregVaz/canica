import AppKit
import CanicaCore
import SwiftUI

/// The centre of the window: the 3D mouse, one dot per control, and the way to turn the model.
/// It reports where each control is drawn through `ControlAnchors`.
struct MouseStage: View {
    let mouse: MouseModel
    let litControls: Set<Control>
    let selectedControl: Control?
    var isPaused = false
    let onSelect: (Control) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.displayScale) private var displayScale

    @ViewState private var camera = OrbitCamera.start
    @ViewState private var dragOrigin: OrbitCamera?
    @ViewState private var reset: Task<Void, Never>?
    private let host = MouseModelHost.shared

    /// Distance, in points, within which a click on the model picks a control.
    fileprivate static let pickRadius: CGFloat = 24

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                if let image = host.image {
                    // A draft has fewer pixels than the stage: it is stretched to the same size.
                    Image(decorative: image, scale: displayScale)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: Self.pixels(size.width, displayScale) / displayScale,
                               height: Self.pixels(size.height, displayScale) / displayScale)
                        .position(x: size.width / 2, y: size.height / 2)
                        .allowsHitTesting(false)
                    ForEach(mouse.controls, id: \.self) { control in
                        if let anchor = ErgoLayout.controlPoints[control] {
                            let position = camera.project(anchor.point.doubles, in: size)
                            let visibility = Self.visibility(of: anchor, camera: camera)
                            ControlDot(control: control, isLit: litControls.contains(control),
                                       isSelected: selectedControl == control, reduceMotion: reduceMotion,
                                       visibility: visibility)
                                .position(position)
                        }
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(turn)
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { _ in goHome() })
            .simultaneousGesture(SpatialTapGesture().onEnded { pick(at: $0.location, in: size) })
            .task(id: renderKey(size)) { host.request(request(size)) }
            .onDisappear { reset?.cancel() }
        }
        .accessibilityHidden(true)
    }

    // MARK: Rendering

    private struct RenderKey: Equatable {
        var size: CGSize
        var scale: CGFloat
        var camera: OrbitCamera
        var lit: Set<Control>
        var selected: Control?
        var dark: Bool
        var contrast: ColorSchemeContrast
        var epoch: Int
        var isTurning: Bool
    }

    private func renderKey(_ size: CGSize) -> RenderKey {
        RenderKey(size: size, scale: displayScale, camera: camera, lit: isPaused ? [] : litControls, selected: selectedControl,
                  dark: colorScheme == .dark, contrast: contrast, epoch: host.epoch, isTurning: isTurning)
    }

    private var isTurning: Bool { dragOrigin != nil || reset != nil }

    private static func pixels(_ points: CGFloat, _ scale: CGFloat) -> CGFloat { CGFloat(max(Int((points * scale).rounded()), 1)) }

    private func request(_ size: CGSize) -> RenderRequest {
        RenderRequest(camera: camera, width: Int(Self.pixels(size.width, displayScale)),
                      height: Int(Self.pixels(size.height, displayScale)),
                      lit: isPaused ? [] : litControls, selected: selectedControl,
                      appearance: colorScheme == .dark ? .dark : .light,
                      accent: Self.accent(dark: colorScheme == .dark, highContrast: contrast == .increased),
                      isDraft: isTurning)
    }

    /// The accent of the interface, resolved for the appearance the model is drawn in.
    private static func accent(dark: Bool, highContrast: Bool) -> CGColor {
        let name: NSAppearance.Name = switch (dark, highContrast) {
        case (true, true): .accessibilityHighContrastDarkAqua
        case (true, false): .darkAqua
        case (false, true): .accessibilityHighContrastAqua
        case (false, false): .aqua
        }
        var resolved = CGColor(gray: 0.5, alpha: 1)
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance { resolved = NSColor(Color.marble).cgColor }
        return resolved
    }

    // MARK: Turning

    private var turn: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                reset?.cancel()
                reset = nil
                let origin = dragOrigin ?? camera
                dragOrigin = origin
                var turned = origin
                turned.drag(dx: Double(value.translation.width), dy: Double(value.translation.height))
                camera = turned
            }
            .onEnded { _ in dragOrigin = nil }
    }

    /// Back to the starting view: animated, unless Reduce Motion is on.
    private func goHome() {
        reset?.cancel()
        let from = camera, home = OrbitCamera.start
        guard !reduceMotion else {
            camera = home
            return
        }
        reset = Task { @MainActor in
            let steps = 24
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(14))
                if Task.isCancelled { return }
                let t = Double(step) / Double(steps)
                let eased = 1 - pow(1 - t, 3)
                camera = from.turning(to: home, progress: eased)
            }
            camera = home
            reset = nil
        }
    }

    // MARK: Picking

    private func pick(at location: CGPoint, in size: CGSize) {
        if let control = Self.control(at: location, camera: camera, size: size, among: mouse.controls) { onSelect(control) }
    }

    /// The control whose dot is nearest to a click, if one is close enough.
    static func control(at location: CGPoint, camera: OrbitCamera, size: CGSize, among controls: [Control]) -> Control? {
        var best: (control: Control, distance: CGFloat)?
        for control in controls {
            guard let anchor = ErgoLayout.controlPoints[control] else { continue }
            let position = camera.project(anchor.point.doubles, in: size)
            let distance = hypot(position.x - location.x, position.y - location.y)
            if distance <= pickRadius, distance < (best?.distance ?? .infinity) { best = (control, distance) }
        }
        return best?.control
    }

    /// 1 when the control faces the camera, fading to a quarter when it turns away.
    static func visibility(of anchor: (point: Vec3, normal: Vec3), camera: OrbitCamera) -> Double {
        let facing = camera.facing(normal: anchor.normal.doubles, at: anchor.point.doubles)
        let t = min(max((facing + 0.15) / 0.5, 0), 1)
        return 0.25 + 0.75 * t * t * (3 - 2 * t)
    }
}

extension SIMD3<Float> {
    var doubles: SIMD3<Double> { SIMD3<Double>(Double(x), Double(y), Double(z)) }
}

/// Only a drawing: clicks on the model go through the stage, which picks the nearest control, so
/// that a drag that starts on a dot turns the model like any other drag.
private struct ControlDot: View {
    let control: Control
    let isLit: Bool
    let isSelected: Bool
    let reduceMotion: Bool
    let visibility: Double

    var body: some View {
        Circle()
            .fill(isLit ? Color.marble : Color(nsColor: .windowBackgroundColor))
            .overlay(Circle().stroke(isLit || isSelected ? Color.marble : Color.secondary, lineWidth: 1.5))
            // A lit dot also grows: color is never the only signal.
            .frame(width: isLit ? 12 : 7, height: isLit ? 12 : 7)
            .frame(width: 24, height: 24)
            .opacity(visibility)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isLit)
            .allowsHitTesting(false)
            .anchorPreference(key: ControlAnchors.self, value: .center) { [control: .init(dot: $0, visibility: visibility)] }
    }
}

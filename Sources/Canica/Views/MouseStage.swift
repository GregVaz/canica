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

    @ViewState private var input = StageInput()
    @ViewState private var resizing = ResizeSettling()
    private let host = MouseModelHost.shared

    /// Distance, in points, within which a click on the model picks a control.
    fileprivate static let pickRadius: CGFloat = 24
    /// A control that shows less than this is hidden behind the model or turned away: its dot cannot be picked.
    static let pickableVisibility = 0.5
    /// How long a size must hold still, in seconds, before the final picture replaces the draft.
    private static let settleDelay = 0.15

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
                            let position = input.camera.project(anchor.point.doubles, in: size)
                            let visibility = Self.visibility(of: anchor, camera: input.camera, heights: host.heights[control])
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
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { input.moved(by: $0.translation) }
                .onEnded { value in input.released(at: value.startLocation) { pick(at: $0, in: size) } })
            .task(id: request(size)) { await show(request(size), size: size) }
            .onDisappear { input.stop() }
        }
        .accessibilityHidden(true)
    }

    // MARK: Rendering

    private func request(_ size: CGSize) -> RenderRequest {
        RenderRequest(camera: input.camera, width: Int(Self.pixels(size.width, displayScale)),
                      height: Int(Self.pixels(size.height, displayScale)),
                      lit: isPaused ? [] : litControls, selected: selectedControl,
                      appearance: colorScheme == .dark ? .dark : .light,
                      accent: Self.accent(dark: colorScheme == .dark, highContrast: contrast == .increased),
                      epoch: host.epoch, isDraft: input.isTurning)
    }

    /// A size that is still changing gets drafts; the final picture comes when it has held still for a moment.
    private func show(_ asked: RenderRequest, size: CGSize) async {
        if resizing.isResizing(to: size) {
            var draft = asked
            draft.isDraft = true
            host.request(draft)
            try? await Task.sleep(for: .seconds(Self.settleDelay))
            if Task.isCancelled { return }
        }
        resizing.settle(size)
        host.request(asked)
    }

    private static func pixels(_ points: CGFloat, _ scale: CGFloat) -> CGFloat { CGFloat(max(Int((points * scale).rounded()), 1)) }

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

    // MARK: Picking

    private func pick(at location: CGPoint, in size: CGSize) {
        if let control = Self.control(at: location, camera: input.camera, size: size, among: mouse.controls, heights: host.heights) {
            onSelect(control)
        }
    }

    /// The control whose dot is nearest to a click, if one is close enough and in view.
    static func control(at location: CGPoint, camera: OrbitCamera, size: CGSize, among controls: [Control],
                        heights: [Control: HeightMap] = [:]) -> Control? {
        var best: (control: Control, distance: CGFloat)?
        for control in controls {
            guard let anchor = ErgoLayout.controlPoints[control],
                  visibility(of: anchor, camera: camera, heights: heights[control]) >= pickableVisibility else { continue }
            let position = camera.project(anchor.point.doubles, in: size)
            let distance = hypot(position.x - location.x, position.y - location.y)
            if distance <= pickRadius, distance < (best?.distance ?? .infinity) { best = (control, distance) }
        }
        return best?.control
    }

    /// 1 when the control faces the camera and nothing stands in the way, fading to 0 as it turns edge on or goes behind the model.
    static func visibility(of anchor: (point: Vec3, normal: Vec3), camera: OrbitCamera, heights: HeightMap?) -> Double {
        let turned = smooth(camera.facing(normal: anchor.normal.doubles, at: anchor.point.doubles), from: -0.05, to: 0.12)
        guard turned > 0 else { return 0 }
        guard let heights else { return turned }
        let clearance = heights.clearance(from: anchor.point, towards: camera.eye.floats)
        return turned * smooth(Double(clearance), from: -1.0, to: 0.5)
    }

    private static func smooth(_ x: Double, from low: Double, to high: Double) -> Double {
        let t = min(max((x - low) / (high - low), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Tells a live resize, whose pictures are drafts, from a size that has held still.
struct ResizeSettling {
    private var settled: CGSize?

    func isResizing(to size: CGSize) -> Bool { settled != nil && settled != size }

    mutating func settle(_ size: CGSize) { settled = size }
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

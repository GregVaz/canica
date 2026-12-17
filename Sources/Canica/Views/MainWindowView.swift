import CanicaCore
import SwiftUI

struct MainWindowView: View {
    @Environment(\.colorScheme) private var scheme
    let model: AppModel
    let openAccessibilitySettings: () -> Void

    private static let columnWidth: CGFloat = 210

    private var mouse: MouseModel { model.connectedMouse ?? MouseModel.all[0] }

    private var message: StatusMessage {
        StatusMessage(hasPermission: model.hasPermission, isListening: model.isListening,
                      saveError: model.saveError, isConnected: model.connectedMouse != nil)
    }

    private var connection: ConnectionLine {
        ConnectionLine(hasPermission: model.hasPermission, isListening: model.isListening,
                       mouseName: model.connectedMouse?.name)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                column(.left, [.forward, .back], at: [0.16, 0.36])
                MouseStage(mouse: mouse, litControls: model.litControls, selectedControl: model.selectedControl,
                           isPaused: model.isPaused, onSelect: { model.selectedControl = $0 })
                    .padding(.vertical, 10)
                    // Only drawings are dimmed: dimmed text cannot keep 4.5:1 (the secondary text is 3.95:1 undimmed in light).
                    .opacity(model.isPaused ? 0.6 : 1)
                // Ordered like their dots on the model (the right tilt is the highest), so that no two lines cross.
                column(.right, [.tiltRight, .wheelClick, .tiltLeft], at: [0.17, 0.34, 0.56])
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlayPreferenceValue(ControlAnchors.self) { anchors in
                GeometryReader { proxy in lines(anchors, in: proxy) }
            }
            Divider()
            StatusBar(message: message, mouseName: mouse.name, openAccessibilitySettings: openAccessibilitySettings)
                .background(.bar)
        }
        .frame(minWidth: 760, minHeight: 540)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: mouse.name).font(.title2.weight(.semibold))
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    connectionText.font(.callout).foregroundStyle(.secondary)
                    if model.isPaused {
                        Text(verbatim: "·").foregroundStyle(.secondary)
                        Text("Paused").font(.callout.weight(.semibold))
                    }
                }
            }
            Spacer()
            Button { model.isPaused.toggle() } label: {
                if model.isPaused { Text("Resume") } else { Text("Pause") }
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    private var statusColor: Color {
        switch connection {
        case .connected: model.isPaused ? Color.secondary : Color.marble
        case .noMouse: Color.secondary
        case .needsPermission, .notListening: Color.orange
        }
    }

    private var connectionText: Text {
        switch connection {
        case .connected: Text("Connected")
        case .noMouse: Text("No mouse connected")
        case .needsPermission: Text("Needs permission")
        case .notListening: Text("Not receiving buttons")
        }
    }

    // MARK: Labels

    /// Labels sit at a fraction of the height, close to their dots, so the lines stay short.
    private func column(_ side: ControlLabel.Side, _ controls: [Control], at fractions: [CGFloat]) -> some View {
        GeometryReader { proxy in
            ForEach(Array(controls.enumerated()), id: \.element) { index, control in
                label(control, side: side)
                    .frame(width: Self.columnWidth)
                    .position(x: Self.columnWidth / 2, y: proxy.size.height * fractions[index])
            }
        }
        .frame(width: Self.columnWidth)
    }

    private func label(_ control: Control, side: ControlLabel.Side) -> some View {
        ControlLabel(
            control: control, action: model.action(for: control), side: side,
            isLit: model.litControls.contains(control),
            isPresented: Binding(
                get: { model.selectedControl == control },
                set: { if !$0, model.selectedControl == control { model.selectedControl = nil } }),
            picker: {
                ActionPicker(control: control, current: model.action(for: control),
                             onChoose: { model.assign($0, to: control); model.selectedControl = nil },
                             onDismiss: { model.selectedControl = nil })
            })
    }

    // MARK: Lines

    private func lines(_ anchors: [Control: ControlAnchors.Entry], in proxy: GeometryProxy) -> some View {
        ZStack {
            ForEach(Control.allCases, id: \.self) { control in
                if let dotAnchor = anchors[control]?.dot, let labelAnchor = anchors[control]?.label {
                    let dot = proxy[dotAnchor]
                    let label = proxy[labelAnchor]
                    let isLeft = label.midX < proxy.size.width / 2
                    let start = CGPoint(x: isLeft ? label.maxX + 2 : label.minX - 2, y: label.midY)
                    // The line stops at the edge of the dot, not at its middle.
                    let length = max(hypot(dot.x - start.x, dot.y - start.y), 1)
                    let gap: CGFloat = model.litControls.contains(control) ? 7 : 5
                    let end = CGPoint(x: dot.x - (dot.x - start.x) / length * gap, y: dot.y - (dot.y - start.y) / length * gap)
                    let isLit = model.litControls.contains(control)
                    let line = Path { path in
                        path.move(to: start)
                        path.addLine(to: end)
                    }
                    // A thin edge of the opposite tone around the core, so the line reads over the window and over the dark body.
                    let dark = scheme == .dark
                    ZStack {
                        line.stroke((dark ? Color.black : Color.white).opacity(0.5), style: StrokeStyle(lineWidth: isLit ? 4 : 3, lineCap: .round))
                        line.stroke(isLit ? Color.marble : (dark ? Color.white.opacity(0.8) : Color.black.opacity(0.6)),
                                    style: StrokeStyle(lineWidth: isLit ? 2 : 1.1, lineCap: .round))
                    }
                    .opacity((model.isPaused ? 0.6 : 1) * (anchors[control]?.visibility ?? 1))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

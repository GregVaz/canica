import CanicaCore
import SwiftUI

/// The content of the popover of a control: the list of actions, or the shortcut recorder.
struct ActionPicker: View {
    let control: Control
    let current: Action
    let onChoose: (Action) -> Void
    let onDismiss: () -> Void
    /// Opens straight into the recorder. For tests and renders.
    var startsRecording = false

    @ViewState private var isRecording = false

    var body: some View {
        Group {
            if isRecording || startsRecording {
                ShortcutRecorder(onRecord: { onChoose(.shortcut($0)) }, onCancel: { isRecording = false; if startsRecording { onDismiss() } })
            } else {
                list
            }
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ActionCatalog.groups.enumerated()), id: \.offset) { index, group in
                    if index > 0 { Divider().padding(.vertical, 4) }
                    if let title = group.title {
                        Text(LocalizedStringKey(title))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 26)
                            .padding(.vertical, 3)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(group.actions, id: \.self) { action in
                        row(title: ActionCatalog.listTitle(for: action), isCurrent: current == action) { onChoose(action) }
                    }
                }
                Divider().padding(.vertical, 4)
                shortcutRow
            }
            .padding(6)
        }
        .frame(width: 240)
        .frame(maxHeight: 480)
    }

    @ViewBuilder private var shortcutRow: some View {
        if case .shortcut(let combo) = current {
            row(title: .verbatim(combo.display), isCurrent: true) { isRecording = true }
        }
        Button { isRecording = true } label: {
            Text("Keyboard shortcut…")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 26)
                .padding(.trailing, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(PickerRowStyle())
    }

    private func row(title: LocalizedTitle, isCurrent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.marble)
                    .opacity(isCurrent ? 1 : 0)
                    .frame(width: 14)
                    .accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(PickerRowStyle())
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

private struct PickerRowStyle: ButtonStyle {
    @ViewState private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : isHovering ? 0.08 : 0)))
            .onHover { isHovering = $0 }
    }
}

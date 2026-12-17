import CanicaCore
import SwiftUI

/// The name of a control and, below it, its action. Pressing it opens the action picker.
struct ControlLabel: View {
    enum Side { case left, right }

    let control: Control
    let action: Action
    let side: Side
    let isLit: Bool
    let isPresented: Binding<Bool>
    let picker: () -> ActionPicker

    @ViewState private var isHovering = false

    private var alignment: HorizontalAlignment { side == .left ? .trailing : .leading }

    var body: some View {
        Button { isPresented.wrappedValue = true } label: {
            VStack(alignment: alignment, spacing: 2) {
                Text(LocalizedStringKey(ActionCatalog.title(for: control)))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(isLit ? Color.marble : Color.primary)
                Text(ActionCatalog.labelTitle(for: action))
                    .font(.callout)
                    .foregroundStyle(isLit ? Color.marble : Color.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(side == .left ? .trailing : .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: side == .left ? .trailing : .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(isHovering || isPresented.wrappedValue ? Color.primary.opacity(0.07) : .clear))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .popover(isPresented: isPresented, arrowEdge: side == .left ? .trailing : .leading) { picker() }
        .anchorPreference(key: ControlAnchors.self, value: .bounds) { [control: .init(label: $0)] }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityValue(isLit ? localized("Pressed") : "")
        .accessibilityHint(Text("Choose an action"))
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityText: String {
        let title: String
        switch ActionCatalog.labelTitle(for: action) {
        case .key(let key): title = localized(key)
        case .verbatim(let text): title = text
        }
        return String(format: localized("%@ button, %@"), localized(ActionCatalog.title(for: control)), title)
    }
}

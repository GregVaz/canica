import SwiftUI

/// The bottom of the window: the one problem that matters now, or the hint.
struct StatusBar: View {
    let message: StatusMessage
    let mouseName: String
    let openAccessibilitySettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: message == .hint ? "info.circle" : "exclamationmark.triangle.fill")
                .foregroundStyle(message == .hint ? Color.secondary : Color.orange)
                .font(.title3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                switch message {
                case .needsPermission:
                    Text("Canica needs Accessibility access").font(.callout.weight(.semibold))
                    Text("It uses it to receive the extra buttons of your mouse. It does not receive the keys you type or the pointer movement.")
                    Text("Not in the list? Add Canica with the + button.")
                case .permissionNotWorking:
                    Text("Accessibility access is not working").font(.callout.weight(.semibold))
                    Text("macOS kept the permission of an older copy of Canica. Remove Canica from the list with the minus button and add it again.")
                case .saveFailed(let reason):
                    Text("Your changes could not be saved").font(.callout.weight(.semibold))
                    Text(verbatim: reason)
                    Text("The change works until Canica quits.")
                case .noMouse:
                    Text(verbatim: localized("Connect your %@ to use these actions.", mouseName))
                case .hint:
                    Text(verbatim: localized("Press a button on your mouse to see it light up.") + " " + localized("Drag the model to turn it."))
                }
            }
            .font(.callout)
            .foregroundStyle(message == .hint || message == .noMouse ? Color.secondary : Color.primary)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            if message.opensAccessibilitySettings {
                Button("Open Accessibility Settings", action: openAccessibilitySettings)
                    .controlSize(.large)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

import AppKit
import CanicaCore
import SwiftUI

/// Receives the key presses while the recorder is open, and only then. The monitor is removed when
/// the recorder closes, so Canica never listens to the keyboard otherwise.
@MainActor final class ShortcutMonitor {
    private var token: Any?
    var onOutcome: ((ShortcutCapture.Outcome) -> Void)?

    func start() {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let (code, flags, characters, isRepeat) = (event.keyCode, event.modifierFlags, event.charactersIgnoringModifiers, event.isARepeat)
            let handled = MainActor.assumeIsolated {
                guard let self else { return false }
                if !isRepeat {
                    self.onOutcome?(ShortcutCapture.outcome(keyCode: code, modifiers: flags, characters: characters))
                }
                return true
            }
            // Swallowed: the key must not also reach the window.
            return handled ? nil : event
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }

    isolated deinit { stop() }
}

/// Asks for a key combination. Escape or the button goes back without changing anything.
struct ShortcutRecorder: View {
    let onRecord: (KeyCombo) -> Void
    let onCancel: () -> Void

    @ViewState private var monitor = ShortcutMonitor()
    @ViewState private var problem: Outcome?

    enum Outcome { case needsModifier, unsupportedKey }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Keyboard shortcut")
                .font(.headline)
            Text("Press the keys now.")
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.marble, lineWidth: 1.5))
                .accessibilityLabel(Text("Press the keys now."))
            Group {
                switch problem {
                case .needsModifier: Text("Hold Command, Option or Control as well, or press a function key.")
                case .unsupportedKey: Text("That key cannot be used. Try another one.")
                case nil: Text("Use Command, Option or Control with a key, or a function key alone. Escape goes back.")
                }
            }
            .font(.callout)
            .foregroundStyle(problem == nil ? Color.secondary : Color.primary)
            .fixedSize(horizontal: false, vertical: true)
            Text("macOS handles some shortcuts before Canica sees them, so those cannot be recorded.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
            }
        }
        .padding(16)
        .frame(width: 280)
        .onAppear {
            monitor.onOutcome = { outcome in
                switch outcome {
                case .accepted(let combo): onRecord(combo)
                case .cancelled: onCancel()
                case .needsModifier:
                    problem = .needsModifier
                    AccessibilityNotification.Announcement(localized("Hold Command, Option or Control as well, or press a function key.")).post()
                case .unsupportedKey:
                    problem = .unsupportedKey
                    AccessibilityNotification.Announcement(localized("That key cannot be used. Try another one.")).post()
                }
            }
            monitor.start()
        }
        .onDisappear { monitor.stop() }
    }
}

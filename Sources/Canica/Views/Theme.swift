import AppKit
import SwiftUI

typealias ViewState = SwiftUI.State

extension Color {
    /// The accent of Canica, for what is live or selected and nothing else.
    static let marble = Color(nsColor: NSColor(name: nil) { appearance in
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: NSColor(srgbRed: 0x35 / 255.0, green: 0xD6 / 255.0, blue: 0xA4 / 255.0, alpha: 1)
        case .accessibilityHighContrastDarkAqua: NSColor(srgbRed: 0x6B / 255.0, green: 0xF0 / 255.0, blue: 0xC4 / 255.0, alpha: 1)
        case .accessibilityHighContrastAqua: NSColor(srgbRed: 0x06 / 255.0, green: 0x6A / 255.0, blue: 0x4F / 255.0, alpha: 1)
        default: NSColor(srgbRed: 0x0B / 255.0, green: 0x8F / 255.0, blue: 0x6A / 255.0, alpha: 1)
        }
    })
}

extension Text {
    init(_ title: LocalizedTitle) {
        switch title {
        case .key(let key): self.init(LocalizedStringKey(key))
        case .verbatim(let text): self.init(verbatim: text)
        }
    }
}

/// Looks a key up in the strings of the app bundle. Without a bundle, as with `swift run`, the
/// key itself is the English text.
func localized(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

func localized(_ key: String, _ argument: String) -> String {
    String(format: NSLocalizedString(key, comment: ""), argument)
}

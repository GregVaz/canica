import CanicaCore
import SwiftUI

/// Where each control is drawn: its dot on the mouse and its label. The window joins them with a line.
struct ControlAnchors: PreferenceKey {
    struct Entry {
        var dot: Anchor<CGPoint>?
        var label: Anchor<CGRect>?
    }

    static let defaultValue: [Control: Entry] = [:]

    static func reduce(value: inout [Control: Entry], nextValue: () -> [Control: Entry]) {
        for (control, entry) in nextValue() {
            var merged = value[control] ?? Entry()
            if let dot = entry.dot { merged.dot = dot }
            if let label = entry.label { merged.label = label }
            value[control] = merged
        }
    }
}

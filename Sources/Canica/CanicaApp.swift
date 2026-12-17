import AppKit
import SwiftUI

@main struct CanicaApp: App {
    private let model = AppModel()

    init() {
        NSApplication.shared.setActivationPolicy(.accessory)
        model.start()
    }

    var body: some Scene {
        MenuBarExtra("Canica", systemImage: "computermouse") {
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
    }
}

/// The one problem the bottom of the window shows, chosen from the state of the app.
enum StatusMessage: Equatable {
    case needsPermission
    /// The permission is granted but macOS refused the tap: it kept the grant of an older copy.
    case permissionNotWorking
    case saveFailed(reason: String)
    case noMouse
    /// Nothing is wrong.
    case hint

    /// Most important first.
    init(hasPermission: Bool, isListening: Bool, saveError: String?, isConnected: Bool) {
        if !hasPermission {
            self = .needsPermission
        } else if !isListening {
            self = .permissionNotWorking
        } else if let saveError {
            self = .saveFailed(reason: saveError)
        } else if !isConnected {
            self = .noMouse
        } else {
            self = .hint
        }
    }

    var opensAccessibilitySettings: Bool {
        self == .needsPermission || self == .permissionNotWorking
    }
}

/// The short state shown in the header and in the menu bar menu.
enum ConnectionLine: Equatable {
    case needsPermission
    /// The permission is granted but macOS refused the tap.
    case notListening
    case noMouse
    case connected(name: String)

    init(hasPermission: Bool, isListening: Bool, mouseName: String?) {
        if !hasPermission {
            self = .needsPermission
        } else if !isListening {
            self = .notListening
        } else if let mouseName {
            self = .connected(name: mouseName)
        } else {
            self = .noMouse
        }
    }
}

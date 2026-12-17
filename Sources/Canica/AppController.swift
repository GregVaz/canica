import AppKit
import Observation
import SwiftUI

/// Owns the menu bar item and the window. The app lives in the menu bar; it shows in the Dock and
/// in Cmd+Tab only while the window is open.
@MainActor final class AppController: NSObject, NSMenuDelegate, NSWindowDelegate {
    private static let seenWindowKey = "hasShownWindow"
    private static let accessibilitySettings =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    let model: AppModel
    let login: LoginItemModel
    private let defaults: UserDefaults
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var window: NSWindow?

    init(model: AppModel, login: LoginItemModel, defaults: UserDefaults = .standard) {
        self.model = model
        self.login = login
        self.defaults = defaults
        super.init()
    }

    func start() {
        model.start()
        installMainMenu()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        updateIcon()
        // The window opens by itself the first time, and whenever the permission is missing.
        if !defaults.bool(forKey: Self.seenWindowKey) || !model.hasPermission {
            showWindow()
        }
    }

    // MARK: Menu bar

    /// Dimmed while Canica does nothing. Re-armed on every change: no timers.
    private func updateIcon() {
        let image = NSImage(systemSymbolName: "computermouse", accessibilityDescription: "Canica")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.appearsDisabled = model.isPaused || !model.hasPermission || !model.isListening
        withObservationTracking {
            _ = (model.isPaused, model.hasPermission, model.isListening)
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.updateIcon() } }
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        login.refresh()
        let plan = MenuPlan(
            connection: ConnectionLine(hasPermission: model.hasPermission, isListening: model.isListening,
                                       mouseName: model.connectedMouse?.name),
            isPaused: model.isPaused, loginIsOn: login.isOn, loginProblem: login.problem)
        menu.removeAllItems()
        for entry in plan.entries { menu.addItem(item(for: entry)) }
    }

    private func item(for entry: MenuPlan.Entry) -> NSMenuItem {
        switch entry {
        case .separator:
            return .separator()
        case .status(let line):
            let title = switch line {
            case .connected(let name): localized("Connected: %@", name)
            case .noMouse: localized("No mouse connected")
            case .needsPermission: localized("Needs permission")
            case .notListening: localized("Not receiving buttons")
            }
            return disabledItem(title)
        case .pause(let isPaused):
            return NSMenuItem(title: isPaused ? localized("Resume") : localized("Pause"), action: #selector(togglePause), target: self)
        case .openWindow:
            return NSMenuItem(title: localized("Open Canica…"), action: #selector(openWindow), target: self)
        case .openAtLogin(let isOn):
            let item = NSMenuItem(title: localized("Open at Login"), action: #selector(toggleLogin), target: self)
            item.state = isOn ? .on : .off
            return item
        case .loginNote(let problem):
            let text = switch problem {
            case .needsApproval: localized("Allow Canica in System Settings under General > Login Items & Extensions.")
            case .failed(let reason): localized("Could not change the login item: %@", reason)
            }
            let item = disabledItem(text)
            item.indentationLevel = 1
            return item
        case .quit:
            return NSMenuItem(title: localized("Quit Canica"), action: #selector(quit), keyEquivalent: "q", target: self)
        }
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func togglePause() { model.isPaused.toggle() }
    @objc private func openWindow() { showWindow() }
    @objc private func toggleLogin() { login.setOn(!login.isOn) }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    // MARK: Window

    func showWindow() {
        defaults.set(true, forKey: Self.seenWindowKey)
        MouseModelHost.shared.wake()
        let window = self.window ?? makeWindow()
        self.window = window
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApplication.shared.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
        syncPictureVisibility()
    }

    /// Minimized or fully covered: nothing is drawn until it is seen again.
    static func isSeen(miniaturized: Bool, occlusion: NSWindow.OcclusionState) -> Bool {
        !miniaturized && occlusion.contains(.visible)
    }

    private func syncPictureVisibility() {
        guard let window else { return }
        MouseModelHost.shared.setVisible(Self.isSeen(miniaturized: window.isMiniaturized, occlusion: window.occlusionState))
    }

    func windowDidMiniaturize(_ notification: Notification) { syncPictureVisibility() }
    func windowDidDeminiaturize(_ notification: Notification) { syncPictureVisibility() }
    func windowDidChangeOcclusionState(_ notification: Notification) { syncPictureVisibility() }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        let host = NSHostingView(rootView: MainWindowView(
            model: model,
            openAccessibilitySettings: { [model] in
                if model.requestAccess() == .openSettings { NSWorkspace.shared.open(Self.accessibilitySettings) }
            }))
        // The window decides its size, not the content.
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width: 760, height: 540)
        window.title = "Canica"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        model.selectedControl = nil
        MouseModelHost.shared.release()
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: localized("Quit Canica"), action: #selector(quit), keyEquivalent: "q", target: self))
        appItem.submenu = appMenu
        let windowItem = NSMenuItem()
        main.addItem(windowItem)
        let windowMenu = NSMenu(title: localized("Window"))
        windowMenu.addItem(NSMenuItem(title: localized("Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenu.addItem(NSMenuItem(title: localized("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowItem.submenu = windowMenu
        NSApplication.shared.mainMenu = main
        NSApplication.shared.windowsMenu = windowMenu
    }
}

private extension NSMenuItem {
    convenience init(title: String, action: Selector, keyEquivalent: String = "", target: AnyObject) {
        self.init(title: title, action: action, keyEquivalent: keyEquivalent)
        self.target = target
    }
}

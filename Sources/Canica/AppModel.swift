import ApplicationServices
import CanicaCore
import Foundation
import Observation

@MainActor @Observable final class AppModel {
    private(set) var connectedMouse: MouseModel?
    private(set) var hasPermission: Bool
    /// False while the permission is missing, or granted but macOS refused the tap (a stale grant).
    private(set) var isListening = false
    private(set) var litControls: Set<Control> = []
    /// Why the last save failed. The change stays in memory.
    var saveError: String?
    var selectedControl: Control?

    var isPaused: Bool {
        didSet {
            guard isPaused != oldValue else { return }
            settings.isPaused = isPaused
            save()
            updateRouter()
        }
    }

    @ObservationIgnored private var settings: Settings
    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let makeTap: (@escaping @Sendable (InputEvent) -> Bool, @escaping @Sendable () -> Void) -> any EventTapping
    @ObservationIgnored private let watcher: any DeviceWatching
    @ObservationIgnored private let isTrusted: @MainActor () -> Bool
    @ObservationIgnored private let promptForAccess: @MainActor () -> Void
    @ObservationIgnored private var hasAskedForAccess = false
    @ObservationIgnored private let runAction: @Sendable (Action) -> Void
    @ObservationIgnored private let tiltLightDuration: Duration
    @ObservationIgnored private var router: InputRouter?
    @ObservationIgnored private var tap: (any EventTapping)?
    @ObservationIgnored private var tiltTimers: [Control: Task<Void, Never>] = [:]
    @ObservationIgnored private var permissionPoll: Task<Void, Never>?

    init(store: SettingsStore,
         makeTap: @escaping (@escaping @Sendable (InputEvent) -> Bool, @escaping @Sendable () -> Void) -> any EventTapping,
         watcher: any DeviceWatching,
         isTrusted: @escaping @MainActor () -> Bool,
         promptForAccess: @escaping @MainActor () -> Void,
         runAction: @escaping @Sendable (Action) -> Void,
         tiltLightDuration: Duration = .milliseconds(250)) {
        let settings = store.load()
        self.store = store
        self.settings = settings
        self.isPaused = settings.isPaused
        self.makeTap = makeTap
        self.watcher = watcher
        self.isTrusted = isTrusted
        self.promptForAccess = promptForAccess
        self.runAction = runAction
        self.tiltLightDuration = tiltLightDuration
        self.hasPermission = isTrusted()
    }

    convenience init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Canica", isDirectory: true)
        self.init(store: SettingsStore(fileURL: folder.appendingPathComponent("config.json")),
                  makeTap: { EventTap(handler: $0, onInterrupted: $1) },
                  watcher: DeviceWatcher(),
                  // The plain check: the variant with a prompt would open the system dialog.
                  isTrusted: { AXIsProcessTrusted() },
                  promptForAccess: {
                      // The key of kAXTrustedCheckOptionPrompt, which Swift 6 cannot read as a global.
                      _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                  },
                  runAction: { ActionRunner().run($0) })
    }

    // MARK: Settings

    /// The mouse whose actions are shown: the connected one, or the first supported one.
    private var currentMouse: MouseModel { connectedMouse ?? MouseModel.all[0] }

    func action(for control: Control) -> Action {
        settings.action(for: control, on: currentMouse)
    }

    func assign(_ action: Action, to control: Control) {
        settings.setAction(action, for: control, on: currentMouse)
        save()
        updateRouter()
    }

    private func save() {
        do {
            try store.save(settings)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    enum AccessStep: Equatable { case askedMacOS, openSettings }

    /// What the access button does. The first click lets macOS list Canica and show its own
    /// dialog, whose button opens the settings: opening them as well would put two windows on
    /// screen. After that, or when the grant exists but does not work, it opens the settings.
    func requestAccess() -> AccessStep {
        guard !hasPermission, !hasAskedForAccess else { return .openSettings }
        hasAskedForAccess = true
        promptForAccess()
        return .askedMacOS
    }

    // MARK: Running

    func start() {
        guard router == nil else { return }
        let router = InputRouter(
            runAction: runAction,
            light: { [weak self] light in
                // Main queue, not a Task: the order of the events must be kept.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.apply(light) }
                }
            })
        self.router = router
        tap = makeTap({ router.handle($0) }, { [weak self] in
            router.eventsWereLost()
            // The permission may be the reason: do not wait for the next poll.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.refreshPermission() }
            }
        })
        watcher.onChange = { [weak self] mouse in self?.mouseChanged(mouse) }
        watcher.start()
        refreshPermission()
        permissionPoll = Task { [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.permissionPollInterval else { return }
                try? await Task.sleep(for: interval)
                self?.refreshPermission()
            }
        }
    }

    var permissionPollInterval: Duration { hasPermission ? .seconds(5) : .seconds(1) }

    /// The tap runs whenever the permission is granted, paused or not: its job while paused is to
    /// mirror the releases of buttons pressed before. The router passes everything else through.
    func refreshPermission() {
        let granted = isTrusted()
        if granted != hasPermission {
            hasPermission = granted
            if !granted {
                tap?.stop()
                router?.forgetPresses()
                isListening = false
                clearLights()
            }
            updateRouter()
        }
        if granted, !isListening, let tap {
            router?.forgetPresses()
            isListening = tap.start()
        }
    }

    private func mouseChanged(_ mouse: MouseModel?) {
        connectedMouse = mouse
        clearLights()
        updateRouter()
    }

    private func updateRouter() {
        var actions: [Control: Action] = [:]
        if let mouse = connectedMouse {
            for control in mouse.controls { actions[control] = settings.action(for: control, on: mouse) }
        }
        router?.update(actions: actions, isActive: hasPermission && !isPaused && connectedMouse != nil)
    }

    // MARK: Lights

    func apply(_ light: InputRouter.Light) {
        switch light {
        case .allReleased:
            clearLights()
        case .pressed(let control):
            litControls.insert(control)
            guard control == .tiltLeft || control == .tiltRight else { return }
            // The mouse repeats the tilt while it is held and sends no release.
            tiltTimers[control]?.cancel()
            tiltTimers[control] = Task { [weak self, duration = tiltLightDuration] in
                try? await Task.sleep(for: duration)
                guard !Task.isCancelled else { return }
                self?.litControls.remove(control)
            }
        case .released(let control):
            litControls.remove(control)
            tiltTimers.removeValue(forKey: control)?.cancel()
        }
    }

    private func clearLights() {
        litControls = []
        for timer in tiltTimers.values { timer.cancel() }
        tiltTimers = [:]
    }
}

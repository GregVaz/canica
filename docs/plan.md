# Canica First Version Implementation Plan

> **For agentic workers:** implement task by task, test first. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A menu bar app that shows the MX Ergo in 3D, lights up the control being pressed and runs the action assigned to it.

**Architecture:** `CanicaCore` is a library with every decision and no system access, so it can be tested. The `Canica` executable connects it to macOS: event tap, device detection, actions and SwiftUI. A script turns the executable into `dist/Canica.app`.

**Tech stack:** Swift 6, Swift Package Manager, Swift Testing, SwiftUI, AppKit, CoreGraphics, IOKit. The 3D model is drawn by our own CPU rasterizer.

**Spec:** [design.md](design.md)

## Global constraints

- macOS 15 or later. No third-party packages. No network code.
- The event tap requests only `otherMouseDown`, `otherMouseUp` and `scrollWheel`.
- It must build with the Command Line Tools alone, through `swift build`.
- Interface text in English and Spanish. Code, comments and commits in English.
- Swift 6 language mode, no warnings from this package's code.
- `@State` does not compile with the macOS 27 SDK and the Command Line Tools, because it became a macro whose plugin ships only with Xcode. Use the alias `typealias ViewState = SwiftUI.State` as `@ViewState` instead. Do not use `@Entry` or `#Preview` either.
- Tests never post events, change the volume, or read or write the real settings file.

## Review focus

1. The mapping changes, Canica is paused or the mouse disconnects between a button's press and release: the release is treated like its press, so no app is left with a button held.
2. The wheel is held tilted: Mission Control opens once, and volume keeps changing.
3. A trackpad scrolls sideways while the mouse is connected: nothing is intercepted.
4. `config.json` is damaged or comes from a newer version: Canica starts with defaults and keeps a copy of the file.
5. macOS disables the event tap because it was slow: Canica enables it again.

## File structure

| File | Responsibility |
|---|---|
| `Package.swift` | Package with `CanicaCore`, `Canica` and `CanicaCoreTests` |
| `Sources/CanicaCore/Control.swift` | The mouse controls |
| `Sources/CanicaCore/MouseModel.swift` | Supported mice, their IDs and controls |
| `Sources/CanicaCore/Action.swift` | Actions and keyboard shortcuts |
| `Sources/CanicaCore/InputInterpreter.swift` | Decides what to do with each event |
| `Sources/CanicaCore/Settings.swift` | Assigned actions and their file |
| `Sources/CanicaCore/OrbitCamera.swift` | Rotation limits and projection of 3D points to the view |
| `Sources/Canica/EventTap.swift` | The `CGEventTap`, on its own thread |
| `Sources/Canica/DeviceWatcher.swift` | Connection of supported mice, through IOKit |
| `Sources/Canica/ActionRunner.swift` | Runs each action |
| `Sources/Canica/AppModel.swift` | State shared with the interface |
| `Sources/Canica/CanicaApp.swift` | Entry point, menu bar item and window |
| `Sources/Canica/Views/*.swift` | Window content, labels, action picker, shortcut recorder |
| `Sources/Canica/Views/MouseStage.swift` | The 3D picture, its labels and dragging |
| `Sources/Canica/Model3D/*.swift` | Model generation (distance fields, surface nets), rasterizer, shading and materials, renderer |
| `Resources/{en,es}.lproj/Localizable.strings`, `Resources/Info.plist` | Text and bundle information |
| `scripts/build-app.sh` | Builds and signs `dist/Canica.app` |
| `.github/workflows/ci.yml` | Builds and tests on macOS |

## Task 1: Core

**Produces:**

```swift
public enum Control: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable { case wheelClick, back, forward, tiltLeft, tiltRight }

public struct MouseModel: Identifiable, Equatable, Sendable {
    public let id: String            // "mx-ergo"
    public let name: String          // "MX Ergo"
    public let vendorID: Int         // 0x046D
    public let productIDs: [Int]     // [0xB01D]
    public let controls: [Control]
    public static let mxErgo: MouseModel
    public static let all: [MouseModel]
    public static func matching(vendorID: Int, productID: Int) -> MouseModel?
}

public struct KeyCombo: Codable, Hashable, Sendable {
    public struct Modifiers: OptionSet, Codable, Hashable, Sendable { /* command, shift, option, control */ }
    public var keyCode: UInt16
    public var modifiers: Modifiers
    public var keyLabel: String      // "K", "F5", "←"
    public var display: String       // "⌃⌥⇧⌘K", modifiers always in that order
}

public enum Action: Codable, Hashable, Sendable {
    case passThrough, missionControl, appExpose, showDesktop, previousDesktop, nextDesktop
    case browserBack, browserForward
    case volumeUp, volumeDown, mute, playPause, nextTrack, previousTrack
    case shortcut(KeyCombo)
    public var repeatsWhileTilted: Bool   // true only for volumeUp and volumeDown
}

public enum InputEvent: Equatable, Sendable {
    case buttonDown(Int), buttonUp(Int)
    case scroll(horizontal: Double, isContinuous: Bool)
}

public struct Decision: Equatable, Sendable {
    public var swallow: Bool
    public var run: Action?
    public var pressed: Control?     // light up
    public var released: Control?    // turn off
}

public struct InputInterpreter: Sendable {
    public init()
    public mutating func handle(_ event: InputEvent, at time: TimeInterval,
                                actions: [Control: Action], isActive: Bool) -> Decision
}

public struct Settings: Codable, Equatable, Sendable {
    public var version: Int                              // 1
    public var isPaused: Bool
    public var actions: [String: [Control: Action]]      // by MouseModel.id
    public static let defaults: Settings
    public func action(for: Control, on: MouseModel) -> Action   // passThrough when missing
    public mutating func setAction(_: Action, for: Control, on: MouseModel)
}

public struct SettingsStore: Sendable {
    public init(fileURL: URL)
    public func load() -> Settings
    public func save(_: Settings) throws                 // atomic, file mode 0600
}

public struct OrbitCamera: Equatable, Sendable {
    public var yaw: Double, pitch: Double                // radians
    public static let start: OrbitCamera
    public mutating func drag(dx: Double, dy: Double)    // 0.008 rad per point; pitch clamped to 0.1...1.45
}
```

Rules the tests pin:

- Buttons 2, 3 and 4 are `wheelClick`, `back` and `forward`. Other buttons return an empty decision.
- `InputEvent.scroll` carries the direction of the device, before macOS applies natural scrolling. Negative is `tiltRight` and positive is `tiltLeft`, defined in one place, because the direction is still to be confirmed on the real mouse.
- A control assigned to `passThrough` is never swallowed, but still lights up.
- The release of a button is swallowed exactly when its press was, whatever changed in between.
- When `isActive` is false, presses and tilts pass through and do not light up.
- Continuous scroll and zero horizontal scroll return an empty decision.
- An assigned tilt swallows every event of the hold. The action runs on the first one, and again only after 0.3 s without tilt events in that direction. Actions that repeat run at most every 0.08 s.
- A tilt action that is a shortcut, or any action other than the two volume ones, runs once per hold.
- Each direction keeps its own timing: tilting left and then right at once runs both actions.
- Tilt events set `pressed`; the interface turns the light off by itself, because there is no release event.
- A missing file gives defaults. A damaged file, or one with `version` above 1, is copied to `config.backup.json` and gives defaults.
- An unknown control or action in the file drops only that entry.

Steps:

- [ ] Write the tests for each rule, one behavior per test, and watch them fail.
- [ ] Implement the files until `swift test` passes.
- [ ] Commit: `feat(core): add controls, actions and event decisions`.

## Task 2: macOS integration

**Consumes:** everything from Task 1.

**Produces:**

```swift
final class EventTap { init(handler: @escaping @Sendable (InputEvent) -> Bool); func start() -> Bool; func stop() }  // true = swallow
@MainActor final class DeviceWatcher { var onChange: ((MouseModel?) -> Void)?; func start() }
struct ActionRunner { func run(_ action: Action) }
@MainActor @Observable final class AppModel {
    var connectedMouse: MouseModel?
    var hasPermission: Bool
    var isPaused: Bool
    var litControls: Set<Control>
    var selectedControl: Control?
    func action(for: Control) -> Action
    func assign(_: Action, to: Control)
}
```

- `EventTap` undoes natural scrolling (`NSEvent.isDirectionInvertedFromDevice`) before it reports a scroll. A scroll with a vertical part, or with Shift held, is not a tilt and passes through: macOS turns Shift plus the wheel into horizontal scroll.
- The tap runs on a dedicated thread, so a slow interface never delays the mouse. The handler does not block: actions run on a separate queue.
- On `tapDisabledByTimeout` or `tapDisabledByUserInput`, the tap is enabled again.
- Events that Canica itself posts carry a marker in `eventSourceUserData` and are ignored.
- `DeviceWatcher` uses IOKit matching notifications and never opens the device.
- Mission Control, App Exposé and Show Desktop run `/System/Applications/Mission Control.app/Contents/MacOS/Mission Control` with no argument, `2` and `1`. Desktops use Control with the left and right arrow keys. Browser Back and Forward use Command with the left and right arrow keys, because Command+[ depends on the keyboard layout and fails on the Latin American one. Media uses system-defined `NSEvent`s of subtype 8.
- `AppModel` notices the Accessibility permission without a restart, and stops the tap if it is withdrawn.
- `CanicaApp.swift` starts as a minimal menu bar item with a quit command, enough to run the app. Task 3 completes it.

- [ ] Implement, build without warnings, commit: `feat(app): connect the event tap, device detection and actions`.

## Task 3: Interface

- [ ] Without permission, the window explains why it is needed and opens the Accessibility settings.
- [ ] Window with connection state, permission notice, model area, labels and action picker, in English and Spanish.
- [ ] Menu bar item: state, pause, open window, open at login (`SMAppService`), quit.
- [ ] Shortcut recorder that accepts a key with at least one modifier, or a function key alone. Escape cancels.
- [ ] `scripts/build-app.sh` builds `dist/Canica.app` with `LSUIElement`, ad hoc signed unless `CANICA_SIGN_IDENTITY` is set.
- [ ] CI builds and tests, with actions pinned by commit hash and read-only permissions.
- [ ] Commit: `feat(app): add the window, menu bar item and app bundle`.

## Task 4: 3D model

- [ ] Generate the MX Ergo body, ball, wheel and buttons in code. Each control is its own set of triangles with its own material, so it can light up and be clicked (hit testing is done on the projected shapes).
- [ ] Add `OrbitCamera.project(_ point: SIMD3<Double>, in size: CGSize) -> CGPoint` to the core, with tests. Project each control's position to the view with it, and draw a line from it to its label.
- [ ] Drag turns the model within the limits of `OrbitCamera`. Reduce Motion turns off the light animation.
- [ ] Draw with our own CPU rasterizer (banded visibility buffer, supersampling in linear light), not RealityKit: it measured 470 MB open and 280 MB after closing, against about 50 MB and 5 MB. Frame buffers and the mesh are page memory, released when the window closes.
- [ ] Render to an image and compare it with the real mouse before accepting it.
- [ ] Commit: `feat(app): show the MX Ergo in 3D`.

## Still to confirm on the real mouse

Nothing here can be tested without a person, the mouse and the Accessibility permission.

- [ ] After granting the permission, listening starts within a few seconds.
- [ ] Back, Forward and the wheel click light up the right part and run their action.
- [ ] Tilting left and right matches the labels, with natural scrolling on and off. If it is reversed, change the sign in `Sources/CanicaCore/Control.swift`, its only definition.
- [ ] Holding a tilt repeats the volume and opens Mission Control only once.
- [ ] Pausing, or switching the mouse off, while a button is held leaves nothing stuck.
- [ ] Scrolling sideways on the trackpad, and Shift plus the wheel, work as before.
- [ ] The buttons still work after sleep and after switching users.

## After this version

Battery level, precision mode button (HID++) and MX Master 2S each get their own plan.

# Canica

**Make the extra buttons of your Logitech MX Ergo do what you want, with a small native Mac app you can read from end to end.**

*Canica* is Spanish for "marble", like the ball under your thumb.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-dark.png">
  <img src="docs/images/window-light.png" alt="The Canica window: the MX Ergo in 3D, with a line from each button to its current action">
</picture>

> **Status: first version, being tested.** The code is complete and its automated tests pass, but the buttons have not been confirmed on the real mouse yet. There is no release to download: you [build it yourself](#build-and-install).

## Why

The MX Ergo has more controls than macOS gives you options for. Logitech's own software can configure them, and so can good open-source tools, but they support dozens of mice, several operating systems, or online services. Canica takes the opposite approach. It supports the few mice its author owns, on macOS only, and stays small enough that you can check what it does before trusting it with your input.

That trust matters. An app that remaps buttons needs the macOS **Accessibility** permission, which lets an app watch and control your keyboard and mouse. Canica is designed to ask for as little as possible and to be easy to verify.

## What it does

- **Show your mouse in 3D.** Drag to turn it. Each button has a label with its current action.
- **Light up what you press.** Press a button on the real mouse and it lights up on the model, so you know that it works and which one it is.
- **Change a button in two clicks.** Click a label and choose an action:

  | Group | Actions |
  |---|---|
  | Windows and desktops | Mission Control, App Exposé, Show Desktop, previous and next desktop |
  | Browser | Back, Forward |
  | Sound and media | Volume up, down and mute, play or pause, next and previous track |
  | Your own | Any keyboard shortcut |

- **Stay out of the way.** It lives in the menu bar, where you can pause it at any time.

The same actions apply in every app. Different actions for each app may come later.

![The 3D model of the MX Ergo from four angles](docs/images/turntable.png)

The model is generated in code and drawn by a small renderer written for this project. It only draws when something changes, and closing the window gives its memory back.

## Build and install

You need macOS 15 or later and a Swift 6 toolchain. The Command Line Tools are enough (`xcode-select --install`); Xcode is not required.

```bash
git clone https://github.com/GregVaz/canica.git
cd canica
swift test              # optional
scripts/build-app.sh    # creates dist/Canica.app
open dist/Canica.app
```

Then:

1. Quit any other app that remaps the mouse, such as Logi Options+ or Mouser. Two of them at once would both act on the same button.
2. The window opens by itself the first time. Later, click the Canica icon in the menu bar and choose **Open Canica…**. There is no Dock icon.
3. Follow the notice in the window to allow Canica in **System Settings > Privacy & Security > Accessibility**.
4. Press a button on the mouse. It should light up on the model.
5. Click a label to choose its action. Until you do, that button works as macOS has it.

To keep the app, move `Canica.app` to your Applications folder before you give it the permission.

**After every new build, macOS may ignore the permission you gave before**, because a build without a developer certificate gets a new signature each time. Remove Canica from the Accessibility list and add it again. If you have a signing certificate, `CANICA_SIGN_IDENTITY="name of the certificate" scripts/build-app.sh` avoids this.

To uninstall, quit Canica, delete the app and delete `~/Library/Application Support/Canica`, the only folder it writes to.

## Principles

1. **No network.** No telemetry, accounts or update checks.
2. **No third-party packages.** Only Swift and the frameworks that come with macOS.
3. **Listen to as little as possible.** Canica receives events from the extra mouse buttons and the scroll wheel. It does not receive the keys you type or the movement of the pointer.
4. **Fail safe.** If Canica is paused, quits or crashes, the mouse goes back to working as usual. Nothing is saved in the mouse.
5. **Small enough to read.** A feature that most people would not miss stays out.

## Supported mice

| Mouse | Status |
|---|---|
| Logitech MX Ergo (Bluetooth) | First version, being tested |
| Logitech MX Master 2S | Planned |

### MX Ergo controls

| Control | Support |
|---|---|
| Back and forward buttons | Yes |
| Wheel click | Yes |
| Wheel tilt, left and right | Yes |
| Precision mode button | Later; needs Logitech's HID++ protocol |
| Left and right click, ball | Not changed |

## Roadmap

- [x] Design and implementation plan
- [x] Detect the MX Ergo and show which control is pressed
- [x] Assign actions to each control
- [x] 3D model
- [ ] Confirm every control on the real mouse, including the direction of the wheel tilt
- [ ] Battery level and the precision mode button
- [ ] MX Master 2S

## Known limits

- macOS does not tell apps which mouse a button press came from. While the MX Ergo is connected, Canica also applies your actions to the same buttons on another mouse. Trackpad and Magic Mouse scrolling is recognized and left alone.
- The permission, the buttons and the actions can only be tested by a person with the mouse. The automated tests cover the decisions, the settings, the interface and the renderer.
- The 3D model is a stylized model made for this project, not Logitech's own.

## Documentation

- [Design](docs/design.md): goals, decisions and the reasons behind them
- [Implementation plan](docs/plan.md): how the first version is built

## Contributing to the code

```
Sources/CanicaCore   What to do with each event, settings, camera. No macOS interface code.
Sources/Canica       Event tap, mouse detection, actions, window and 3D model.
Tests                swift test
```

Work happens on branches, never directly on `main`. To continue on another computer or user account, clone the repository and switch to the branch; nothing else is needed. If `swift test` fails with `plugin for module 'TestingMacros' not found`, run it again: it is a known hiccup of the Command Line Tools.

## Credits

Canica is written from scratch, but it learned a lot from [Mouser](https://github.com/TomBadash/Mouser) by Tom Badash and its contributors, which supports many more mice and also runs on Windows and Linux. The device details for the MX Ergo were confirmed with it.

Canica is an independent project. It is not affiliated with or endorsed by Logitech. Logitech, MX Ergo and MX Master are trademarks of their owner.

## License

[MIT](LICENSE)

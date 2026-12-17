# Canica

**Make the extra buttons of your Logitech MX Ergo do what you want, with a small native Mac app you can read from end to end.**

*Canica* is Spanish for "marble", like the ball under your thumb.

> **Status: early development.** There is no release to download yet. The [roadmap](#roadmap) shows what works today.

## Why

The MX Ergo has more controls than macOS gives you options for. Logitech's own software can configure them, and so can good open-source tools, but they support dozens of mice, several operating systems, or online services. Canica takes the opposite approach. It supports the few mice its author owns, on macOS only, and stays small enough that you can check what it does before trusting it with your input.

That trust matters. An app that remaps buttons needs the macOS **Accessibility** permission, which lets an app watch and control your keyboard and mouse. Canica is designed to ask for as little as possible and to be easy to verify.

## What it will do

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

## Principles

1. **No network.** No telemetry, accounts or update checks.
2. **No third-party packages.** Only Swift and the frameworks that come with macOS.
3. **Listen to as little as possible.** Canica receives events from the extra mouse buttons and the scroll wheel. It does not receive the keys you type or the movement of the pointer.
4. **Fail safe.** If Canica is paused, quits or crashes, the mouse goes back to working as usual. Nothing is saved in the mouse.
5. **Small enough to read.** A feature that most people would not miss stays out.

## Supported mice

| Mouse | Status |
|---|---|
| Logitech MX Ergo (Bluetooth) | In progress |
| Logitech MX Master 2S | Planned |

### MX Ergo controls

| Control | Planned support |
|---|---|
| Back and forward buttons | First version |
| Wheel click | First version |
| Wheel tilt, left and right | First version |
| Precision mode button | Later; needs Logitech's HID++ protocol |
| Left and right click, ball | Not changed |

## Roadmap

- [x] Design and implementation plan
- [ ] Detect the MX Ergo and show which control is pressed
- [ ] Assign actions to each control
- [ ] 3D model
- [ ] Battery level and the precision mode button
- [ ] MX Master 2S

## Known limits

- macOS does not tell apps which mouse a button press came from. While the MX Ergo is connected, Canica also applies your actions to the same buttons on another mouse. Trackpad and Magic Mouse scrolling is recognized and left alone.
- The 3D model is a stylized model made for this project, not Logitech's own.

## Documentation

- [Design](docs/design.md): goals, decisions and the reasons behind them
- [Implementation plan](docs/plan.md): how the first version is built

## Credits

Canica is written from scratch, but it learned a lot from [Mouser](https://github.com/TomBadash/Mouser) by Tom Badash and its contributors, which supports many more mice and also runs on Windows and Linux. The device details for the MX Ergo were confirmed with it.

Canica is an independent project. It is not affiliated with or endorsed by Logitech. Logitech, MX Ergo and MX Master are trademarks of their owner.

## License

[MIT](LICENSE)

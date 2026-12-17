# Canica Design

Approved on 2026-12-17.

## Intent

A light macOS app that remaps the extra buttons of its author's two Logitech mice: the MX Ergo first, the MX Master 2 or 2S later. The author wants software they can understand and trust, without support code for mice they do not own.

## Goals

- See the mouse in 3D with the action of each control next to it.
- Confirm that a physical control works by watching it light up.
- Change an action in two clicks.
- Use little memory and almost no CPU while idle.

## Non-goals

- Windows or Linux.
- Mice other than the two above.
- Different actions for each app in the first version.
- Photorealistic art.

## What would make it a failure

- It connects to the network or depends on third-party packages.
- A button stays stuck, or the mouse stops working, when Canica is paused, quits or crashes.
- It changes how the trackpad behaves.

## Approaches

| Approach | Trade-off |
|---|---|
| **New native app in Swift (chosen)** | Smallest and easiest to audit, uses Apple's frameworks directly. Has to be maintained alone. |
| Move parts of Mouser to Swift | Keeps Python and Qt, which account for most of its memory and size, and adds a second language. |
| New app in Rust | No benefit over Swift here: every API it needs is Apple's and would need bindings. |

## Decisions

- **Platform:** macOS 15 or later, because the `Mutex` of the Synchronization module starts there. Nothing else needs it: the 3D view uses no system 3D framework. Built with Swift Package Manager; Xcode is not required.
- **Events:** one `CGEventTap` that receives only "other" mouse buttons and the scroll wheel. Pointer movement and keyboard events are never requested.
- **Trackpad:** continuous scroll events come from trackpads and the Magic Mouse, and always pass through.
- **Connection:** Canica acts only while a supported mouse is connected. macOS events do not identify their device, so another mouse's buttons are also affected during that time.
- **Wheel tilt:** the mouse repeats the event while the wheel is held. Volume actions repeat; every other action runs once per tilt.
- **3D:** a model generated in code and drawn by a small software rasterizer of our own, on the CPU. It is stylized but keeps the real position of each control. The body is the front silhouette stretched at every z to the width of the top view and the height of the side view, all three traced from product photos (see the geometry notes in the plan), then the socket ring and the thumb scoop are added. The click plates are not separate parts: the seams between them (the centre line, the edges, the rear V, the strip of the Easy-Switch button and the front gap) are drawn in the shading of the one body, as a dark line about 0.6 mm wide read from a distance grid, with a slight bend of the normal on each side. The tabs and the keys are small parts on top. RealityKit showed the same model with 470 MB in use while open and 280 MB after closing the window; the rasterizer needs about 50 MB above the app's start while open and about 5 MB after closing, and draws a drag frame in 12 ms. Its frame buffers and the mesh live in page memory, so closing the window returns them to the system.
- **Icon:** `Resources/AppIcon.icns`, drawn once with the same rasterizer: the trackball alone in its socket ring on the standard rounded shape, with a plain green ground that matches the accent. The 16 and 32 px sizes use a larger shape and no shadow. The generator needs the app's own model code, so it is not kept in the repository.
- **Storage:** one JSON file in `~/Library/Application Support/Canica/`.
- **Language:** the interface is in English and Spanish. Code and documentation are in English.

## MX Ergo facts

Read from a real unit over Bluetooth: product ID `0xB01D`, vendor ID `0x046D`.

| Control | macOS event | HID++ control ID |
|---|---|---|
| Wheel click | other mouse button 2 | `0x0052` |
| Back | other mouse button 3 | `0x0053` |
| Forward | other mouse button 4 | `0x0056` |
| Tilt left / right | horizontal scroll | `0x005B` / `0x005D` |
| Precision mode | none | `0x00ED`, can be diverted |

The sign of the horizontal scroll for each direction must be confirmed on the real mouse.

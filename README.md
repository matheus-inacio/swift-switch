# SwiftSwitch
<img align="right" width="128" height="128" src="SwiftSwitch/Assets.xcassets/Icon.iconset/icon_128x128.png" alt="SwiftSwitch Logo">

SwiftSwitch is a lightweight, minimal Alt+Tab alternative for macOS. 

The main idea behind this project is to use as little system resources as possible while offering a fast and reliable Alt+Tab option that lists both your open windows and running apps without windows.

## Why SwiftSwitch?

The native macOS approach to app switching requires using `Cmd + Tab` to switch between applications, and then `Option + Tab` (or `Cmd + \``) to switch between the windows of a given application. 

SwiftSwitch changes this behavior by listing **all windows of all applications directly**, similar to how window switching works on Linux and Windows.

### Minimal by Design
SwiftSwitch tries to differentiate itself from existing solutions by being purposefully minimal:
- It doesn't show memory-heavy window previews (only icons and titles).
- It doesn't have a ton of configuration options.
- It simply shows a clean list of open windows on your primary display when you press `Option + Tab` (or your configured modifier).
- **It avoids using SwiftUI**, relying instead on pure AppKit to prevent extra memory overhead and keep its footprint as small as possible.

### The Motivation
macOS is a great operating system, but for ultimate productivity, you often find yourself having to install extra background apps to solve its "quirks" (like Raycast, Mac Mouse Fix Helper, and so on). These background utilities end up accumulating and eating away at your Mac's (expensive) RAM. 

The goal with SwiftSwitch is to build the **most lightweight possible** Alt+Tab alternative for Mac, giving those system resources back to the applications you are actually working on.

## Features

- **Alt+Tab (Option+Tab)** — Windows/Linux-style window switching (`Option+Shift` to go backward).
- **All running apps** — Lists apps with active windows as well as apps running without any visible window.
- **Configurable shortcut** — Easily change the activation shortcut in the settings.
- **Launch at login** — Optional.
- **Hide menu bar icon** — Optional.

## Requirements

- macOS (tested on recent versions)
- **Accessibility** permission (System Settings → Privacy & Security → Accessibility) so the app can list and focus windows.

## Build & Run

1. Clone the repo and open `SwiftSwitch.xcodeproj` in Xcode.
2. Build and run (⌘R).

*For development, see [README_SETUP.md](README_SETUP.md) for keeping Accessibility permissions across builds (e.g., using a self-signed certificate).*

## Other Alternatives

If you are looking for a more mature and highly customizable application with features like window previews, custom themes, and complex layouts, here are some excellent alternatives to check out:

- **[AltTab](https://github.com/lwouis/alt-tab-macos)** - A full-featured app that brings the exact Windows Alt+Tab experience to macOS.
- **[DockDoor](https://github.com/ejbills/DockDoor)** - A feature-rich alternative with macOS integration like Dock previews.

## License

GPL-3.0 — see [LICENSE](LICENSE).

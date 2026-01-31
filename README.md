# SwiftSwitch

A lightweight Windows-style Alt+Tab window switcher for macOS. One job, done well.

## Why SwiftSwitch?

| | [AltTab](https://github.com/lwouis/alt-tab-macos) | [DockDoor](https://github.com/ejbills/DockDoor) | **SwiftSwitch** |
|---|---|---|---|
| **Memory** | Higher footprint | Lower | **Lightweight** |
| **Scope** | Full-featured (previews, layouts, themes, …) | Dock previews, Cmd+Tab, layouts, … | **Just window switching** |
| **Apps without windows** | ✓ | ✗ (only lists apps with visible windows) | **✓** |
| **Reliability** | Mature | Can be less reliable | **Focused & reliable** |

- **[AltTab](https://github.com/lwouis/alt-tab-macos)** uses more memory and has a much larger scope than needed if you only want a simple, reliable Alt+Tab.
- **[DockDoor](https://github.com/ejbills/DockDoor)** uses less memory but doesn’t list open applications that have no active (on-screen) windows, and can be less reliable; it also does a lot more than plain window switching.

SwiftSwitch is a **minimal** app: it only switches between windows and running apps. It shows **all regular running apps**—including those with no visible windows—and keeps memory use and complexity low.

## Features

- **Alt+Tab (Option+Tab)** — Windows-style window switching; Option+Shift+Tab to go backward
- **All running apps** — Lists apps with windows and apps running without any visible window (“No windows”)
- **Configurable shortcut** — Change the activation shortcut in settings
- **Display delay** — Optional delay before showing the switcher (avoids flashing on quick taps)
- **Launch at login** — Optional
- **Hide menu bar icon** — Optional

## Requirements

- macOS (tested on recent versions)
- **Accessibility** permission (System Settings → Privacy & Security → Accessibility) so the app can list and focus windows

## Build & Run

1. Clone the repo and open `SwiftSwitch.xcodeproj` in Xcode.
2. Build and run (⌘R).

For development, see [README_SETUP.md](README_SETUP.md) for keeping Accessibility permissions across builds (e.g. self-signed certificate).

## License

GPL-3.0 — see [LICENSE](LICENSE).

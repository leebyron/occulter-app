# Occulter

Occulter keeps your Mac awake while the screen is dark. It lives in the menu bar.

I built it so I could leave a computer-use agent working on my Mac without having the whole room lit up by what it was doing. Locking the Mac interrupted the work. Occulter lets the desktop keep running while the physical display goes black.

[Download for Apple silicon](https://occulter.app/download) · [Website](https://occulter.app) · [Shortcuts and CLI](Automation.md) · [Report a problem](https://github.com/leebyron/occulter-app/issues)

## Using Occulter

Unzip the download and drag Occulter into Applications. The current release is for Apple silicon Macs running macOS 13 or later.

Click the eyes in the menu bar and choose **Hide Screen** (⌃⌥⌘S). If **Stay Awake** is off, Occulter keeps your Mac awake just until you show the screen again. If you already have a timer running, it keeps its original deadline.

Move the trackpad or mouse, or press a key. By default, macOS asks you to authenticate before showing the desktop.

To hide the screen automatically, open **Stay Awake** and choose **Always**, a preset (5m, 15m, 30m, 1h, or 6h), or **Until** for a specific time. Then set **Hide Screen After** to choose how long Occulter waits for inactivity. Both submenus end with **Off**.

Choose **About Occulter…** to open [occulter.app](https://occulter.app/). The number on the right is your installed version.

The eyes get sleepy as the next timer runs down. Click the Stay Awake row to turn it off or resume your last setting. If the timer expires while the screen is hidden, normal macOS sleep and lock behavior resumes. The screen stays covered until wake or system handoff.

**Your session remains unlocked while hidden.** Software can still read and control the desktop, including taking screenshots. Use the macOS Lock Screen when you need to secure the session. Occulter uses private display APIs, and behavior can vary with OS versions and display hardware.

## Build from source

Use a Mac with full Xcode selected as the active developer directory. The deployment target is macOS 13. The build compiles for your Mac’s architecture. Development and live testing have been on Apple silicon. Intel and macOS 13 still need hardware validation.

```sh
git clone https://github.com/leebyron/occulter-app.git
cd occulter-app
./scripts/build.sh
./scripts/run-tests.sh
open build/Occulter.app
```

For regular use, quit the test copy while your screen is visible and move Occulter.app into Applications before enabling login or Terminal integration. For Apple Shortcuts execution, [build with a team signing identity](Automation.md#building).

## License

Copyright © 2026 Lee Byron. Occulter is free software under the [GNU General Public License](LICENSE), version 3 or, at your option, any later version (GPL-3.0-or-later).

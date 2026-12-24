# Occulter

Occulter keeps your Mac awake while the screen is dark. It lives in the menu bar.

I built it so I could leave a computer-use agent working on my Mac without having the whole room lit up by what it was doing. Locking the Mac interrupted the work. Occulter lets the desktop keep running while the physical display goes black.

[Apple silicon](https://occulter.app/download/arm64) · [Intel](https://occulter.app/download/x86_64) · [Website](https://occulter.app) · [Shortcuts and CLI](Automation.md) · [Report a problem](https://github.com/leebyron/occulter-app/issues)

## Using Occulter

Unzip the download and drag Occulter into Applications. Occulter requires macOS 13 or later. Choose the ZIP for your Mac. In About This Mac, look for an Apple chip or an Intel processor.

Click the eyes in the menu bar and choose **Hide Screen** (⌃⌥⌘S). If **Stay Awake** is off, Occulter keeps your Mac awake until you show the screen again or the Mac sleeps. If you already have a timer running, it keeps its original deadline.

Move the trackpad or mouse, or press a key. Occulter briefly ignores wake gestures as the screen goes black so releasing the shortcut doesn’t immediately wake it. By default, macOS asks you to authenticate before showing the desktop.

To hide the screen automatically, open **Stay Awake** and choose **Always**, a preset (5m, 15m, 30m, 1h, or 6h), or **Until** for a specific time. Then set **Hide Screen After** to choose how long Occulter waits for inactivity. Both submenus end with **Off**.

For automatic hiding when you leave, turn on **Stay Awake** and choose **Hide Screen After** → **Walking Away**. The first time, allow Bluetooth access. Settings opens immediately and shows **Looking…** while Occulter checks device types. The list opens automatically with Apple Watches first, then iPhones, then devices whose type is unknown. Choose the watch or phone you carry. Only devices macOS reports as cloud-paired appear. An offline device may appear without a type. Occulter briefly connects during setup and when first opening Settings after a restart to read available device types. It adds the type in parentheses when the name doesn’t already include it. To change the device later, use **Walking Away Device** in Settings. **Restore Defaults** keeps your device selection.

You can also start in Settings. Beside **Walking Away Device**, click **Select Device** and allow Bluetooth access. **Looking…** appears while Occulter checks devices, then the list opens automatically. If you previously denied access, the button opens Bluetooth privacy settings. Choosing a device here leaves **Hide Screen After** unchanged.

Once your device has been nearby, about seven seconds of weak or missing signal can trigger a hide. Recent physical input suppresses it. Choosing a time or **Off** in **Hide Screen After** replaces **Walking Away** and keeps the device selection.

**Require Authentication** defaults to **Always**. Choose **After Being Away** to skip the prompt if your device stays nearby throughout a hide, including a manual hide. Once Occulter loses proximity, returning won’t clear the prompt or show the screen. **Never** skips authentication even after you walk away. Choosing **None** for **Walking Away Device** turns off **Walking Away** and changes **After Being Away** back to **Always**. The same happens if Occulter later identifies your selection as something other than an Apple Watch or iPhone.

Bluetooth estimates proximity. A wall or your wrist can weaken the signal, and a device left on your desk can keep the prompt from appearing. Bluetooth scanning uses power. With **After Being Away**, Occulter monitors proximity even when **Stay Awake** is off so manual hides work. To stop scanning, turn off **Walking Away** and choose **Always**. If Bluetooth is off, walk-away hiding pauses and **After Being Away** requires authentication. If Occulter loses Bluetooth permission, it clears the device selection, turns off **Walking Away** and changes **After Being Away** to **Always**. Choose **Walking Away** again to set it up. Choose **Always** if you want a prompt every time.

Choose **About Occulter…** to open [occulter.app](https://occulter.app/). The number on the right is your installed version.

The eyes get sleepy as the next timer runs down. Click the Stay Awake row to turn it off or resume your last setting. If the timer expires while the screen is hidden, normal macOS sleep and lock behavior resumes. System sleep ends Hide Screen. Your Mac’s Lock Screen settings determine whether you need to authenticate on wake.

By default, keystrokes, clicks and scrolling can reach the active app before the prompt appears. To reduce accidental input, turn on **Block Input While Hidden** in Settings. Drag the Occulter row into the list that opens in System Settings. If the switch stays off, turn it on. Closing the guide with its × leaves Occulter Settings open. Switching to another app or clicking Occulter’s menu bar icon during setup turns the switch off and dismisses both the guide and Occulter Settings. If you turn off access, the switch in Occulter turns off. Occulter remembers your choice and resumes blocking when you restore access. Without access, Hide Screen still works, but physical input can reach the active app. If the switch is on and the filter fails to start, Occulter declines to hide. It releases the filter for authentication. You can turn blocking off independently of authentication.

**Your session remains unlocked while hidden.** Some input can still get through. Software can still read and control the desktop, including taking screenshots. Use the macOS Lock Screen when you need to secure the session. Occulter uses private display APIs, and behavior can vary with OS versions and display hardware.

## Intel Macs

The last Apple silicon-only release was v0.113. If that’s still the [latest release](https://occulter.app/release), the Intel ZIP isn’t available yet. You can build it on your Mac using the instructions below.

## Build from source

Use a Mac with full Xcode selected as the active developer directory. The deployment target is macOS 13. The build compiles for your Mac’s architecture. Development and live testing have been on Apple silicon. Intel and macOS 13 still need hardware validation.

```sh
git clone https://github.com/leebyron/occulter-app.git
cd occulter-app
./scripts/build.sh
./scripts/run-tests.sh
open build/Occulter.app
```

To cross-compile for Intel, run `OCCULTER_ARCH=x86_64 ./scripts/build.sh`. See [release instructions](agents/testing.md#release-from-a-tag) for packaging both architectures.

For regular use, quit the test copy while your screen is visible and move Occulter.app into Applications before enabling login or Terminal integration. For Apple Shortcuts execution, [build with a team signing identity](Automation.md#building).

## License

Copyright © 2026 Lee Byron. Occulter is free software under the [GNU General Public License](LICENSE), version 3 or, at your option, any later version (GPL-3.0-or-later).

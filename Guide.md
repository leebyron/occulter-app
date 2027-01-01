# Using Occulter

[Download Occulter](https://occulter.app/) for macOS 13 or later. If you’re asked to choose a version, open the Apple menu and choose **About This Mac**. Choose [Apple silicon](https://occulter.app/download/arm64) for an Apple chip or [Intel](https://occulter.app/download/x86_64) for an Intel processor.

Open the downloaded .dmg and drag **Occulter** onto the **Applications** folder in the window. Eject the disk image, then open Occulter from Applications. Settings opens automatically the first time you launch Occulter and again after an update changes the available settings, their behavior, or their defaults. Click the eyes in the menu bar to close Settings. Click them again to open the menu.

Occulter and its Shortcuts actions are available in English, French, German, and Spanish. To choose a language for Occulter, go to **System Settings → General → Language & Region → Applications**. Terminal commands and their output stay in English.

## Update Occulter

**Settings… → Automatically Update** is on by default. Occulter checks for updates in the background and downloads them when available. Turn it off to stop future checks.

Once an update is ready, choose **Restart to Update** below **Quit** to reopen Occulter in the new version. This option appears only while your screen is visible and authentication is complete. If you quit normally, Occulter installs the update without reopening.

## Hide and show the screen

- **Hide** — Choose **Hide Screen** or press **⌃⌥⌘S**. If you customize the shortcut, **✦** stands for **⌃⌥⇧⌘**. Your Mac stays awake while the screen is dark. If a timer is already running, it keeps its original deadline.
- **Show** — Move the mouse, swipe the trackpad, or press a key. By default, macOS asks you to authenticate before showing the desktop.

**Your session stays unlocked.** Apps can still read and control the desktop. Use the macOS Lock Screen when you need to secure your Mac.

## Keep your Mac awake

Open **Stay Awake** and choose a duration, **Until** for a specific time, or **Always**. Click the **Stay Awake** row to turn it off or resume your last setting.

When the timer ends, normal sleep and lock settings apply again. If your Mac goes to sleep, Occulter stops hiding the screen.

## Hide the screen automatically

Turn on **Stay Awake**, then open **Hide Screen After**.

- **After inactivity** — Choose a delay shorter than the Stay Awake duration. For example, choose **Stay Awake → 1h** and **Hide Screen After → 5 min** to hide the screen after five idle minutes.
- **When you leave** — Choose **Walking Away** and follow the steps below.
- **Off** — Stop automatic hiding and keep your Stay Awake setting.

### Set up Walking Away

1. Allow Bluetooth access when prompted.
2. Wait for **Looking…** to finish, then select the Apple Watch or iPhone you carry.
3. To switch devices later, open **Settings… → Walking Away Device**.

Open **Walking Away Device** to check each device. Green means nearby, yellow means distant, red means away, and gray means there’s no confirmed signal. Hover over a dot for the signal strength. Readings older than three seconds also show their age. Occulter keeps checking the other devices until you close Settings.

Once Occulter detects your selected device nearby, it waits for ten seconds of consistently weak signal before hiding the screen. It checks the median signal every two seconds. A gap with no readings or a median of −75 dBm or stronger restarts the ten-second wait. If the signal disappears entirely, Occulter hides the screen after 15 seconds without a reading.

If you’re still using the keyboard or mouse, it waits until you’ve stopped for three seconds. If Occulter detects the device nearby again while it waits, it cancels the hide. Turning off Bluetooth pauses automatic hiding by proximity.

## Choose when to authenticate

Open **Settings… → Require Authentication**.

| Choose | When you’ll see a prompt |
| --- | --- |
| **Always** (default) | Every time you show the screen. |
| **After Being Away** | If Occulter could no longer detect your device nearby while the screen was hidden. Coming back won’t dismiss the prompt. |
| **While Away** | If Occulter can’t confirm your device is nearby when you try to show the screen. If your device comes back nearby while the prompt is open, Occulter dismisses it and shows the screen. |
| **Never** | Occulter skips the prompt even if you walked away. |

**After Being Away** and **While Away** both work when you hide the screen manually. Returning alone won’t wake a dark screen. With **While Away**, the latest reading can reveal the desktop on wake if it’s −60 dBm or stronger and less than five seconds old. Three consecutive smoothed readings of −65 dBm or stronger also establish proximity. Select a **Walking Away Device** in Settings first. Bluetooth estimates distance, so a device left on your desk can prevent a prompt. Choose **Always** if you want to be sure.

## Prevent accidental clicks and keystrokes

By default, the app you left open can receive input as you wake the screen. To reduce accidental input, grant Occulter Accessibility access.

1. Open **Settings…** and turn on **Block Input While Hidden**.
2. Drag the Occulter row into the list that opens in System Settings.
3. If the switch beside Occulter is off, turn it on.

Some input can still get through. You can change this setting independently of authentication.

For automation, see [Shortcuts and Terminal commands](Automation.md).

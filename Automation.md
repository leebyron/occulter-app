# Occulter automation

In Shortcuts, create a shortcut and search the action library for **Occulter**. Add one or more actions, then name and save the shortcut. Raycast indexes saved shortcuts. Occulter has no separate Raycast extension.

| Action | Behavior |
| --- | --- |
| Stay Awake | Leave Duration empty for Always, or specify 1–1440 whole minutes. |
| Stay Awake Until | Use the next occurrence of a local clock time. |
| Extend Stay Awake | Add a duration to a timed session, up to 24 hours remaining. |
| Stop Staying Awake | Restore normal sleep behavior. A hidden screen stays covered. |
| Hide Screen | If Stay Awake is off, turn it on temporarily until the screen is shown again. Leave an existing timer or Forever setting alone. |

These actions run inside the app independently of the **Install `occulter` CLI** switch.

**Block Input While Hidden** is off by default. If Accessibility access is turned off, Hide Screen still works without filtering physical input, including from Shortcuts and the CLI. The filter tries to pass scripted events through. Test your automation in a disposable window first. Virtual input devices may look like physical hardware.

## Terminal

Enable **Install `occulter` CLI** in Settings to create a link at `~/.local/bin/occulter`. If the directory isn't on PATH, use that full path. Disable the switch before moving or deleting the app. Restore Defaults leaves the CLI alone. Shell profiles stay unchanged.

```sh
occulter status --json
occulter awake 1h30m
occulter until 17:30
occulter extend 15m
occulter awake forever
occulter toggle
occulter hide
occulter show
occulter stop
```

If the Accessibility guide for **Block Input While Hidden** is open, `hide` returns an error and leaves the guide open. Finish or cancel setup before trying again.

When `hide` temporarily keeps the Mac awake, `status --json` reports both `awake` and `temporaryAwake` as true. There’s no timer to extend. Canceling authentication keeps this temporary setting in effect. System sleep ends both Hide Screen and temporary Stay Awake. macOS handles authentication on wake.

While hidden, `awake` or `until` replaces the temporary setting and stays in effect after you show the screen. Use `stop` to allow normal sleep immediately without showing the desktop. During a temporary session, `toggle` does the same thing. If a timer expires, Occulter leaves Stay Awake off.

The CLI-only `show` requests a normal wake. The **Require Authentication** setting applies just as it does for physical input. Complete any prompt on the Mac. A successful request only confirms that the request was accepted. Check the `covered` status field for the current state.

## Building

Use full Xcode for Swift and App Intents metadata extraction. For local testing with a team signature, set `OCCULTER_SIGN_IDENTITY` to an authorized signing identity before running `./scripts/build.sh`. An ad hoc build can appear in the action library and still fail at execution. Run `./scripts/run-tests.sh command intents auth duration until` for isolated checks.

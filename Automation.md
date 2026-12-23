# Occulter automation

In Shortcuts, create a shortcut and search the action library for **Occulter**. Add one or more actions, then name and save the shortcut. Raycast indexes saved shortcuts. Occulter has no separate Raycast extension.

| Action | Behavior |
| --- | --- |
| Stay Awake | Leave Duration empty for Forever, or specify 1–1440 whole minutes. |
| Stay Awake Until | Use the next occurrence of a local clock time. |
| Extend Stay Awake | Add a duration to a timed session, up to 24 hours remaining. |
| Stop Staying Awake | Restore normal sleep behavior. A hidden screen stays covered. |
| Hide Screen | Requires Stay Awake. To start from Off, add Stay Awake first. |

These actions run inside the app independently of the **Install `occulter` CLI** switch.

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

The CLI-only `show` requests a normal wake. If **Authenticate to Show Screen** is enabled, complete authentication on the Mac. A successful request only confirms that the request was accepted. Check the `covered` status field for the current state.

## Building

Use full Xcode for Swift and App Intents metadata extraction. For local testing with a team signature, set `OCCULTER_SIGN_IDENTITY` to an authorized signing identity before running `./scripts/build.sh`. An ad hoc build can appear in the action library and still fail at execution. Run `./scripts/run-tests.sh command intents auth duration until` for isolated checks.

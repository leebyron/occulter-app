# Architecture

The build links one Objective-C translation unit, app/Shade.m, with app/OcculterIntents.swift. Some headers contain implementation fragments that depend on their inclusion point. Start with main and applicationDidFinishLaunching in Shade.m.

## Session lifecycle

- The menu process owns the session, hotkeys, settings, and power assertion. KeepAwake.h controls idle sleep prevention. AwakeUntil.h handles the Until editor. A fixed session’s original duration determines which automatic hide delays remain selectable. Preserve the preferred delay when temporarily unavailable.
- ShadeState.h defines phases and transitions. Pause reasons can overlap. Clear only the reason that actually ended. Only a fresh hide from Off sets temporaryAwake. Keep it through reconnect, authentication and reblanking. Clear it on return to Awake (including system handoff), or when applyAwake takes over. Never persist it or assign a timer or automatic hide delay to it. syncPower combines the explicit selection and temporary flag, subject to pauses.
- Blackout.h runs the display helper from the same executable. Trace its pipe protocol alongside CrashGuard.h and Recovery.h before changing termination behavior. Preserve per-display calibration and brightness across crashes and reattachment. A protected owner crash requests a real system lock before display restoration.
- DisplayEvents.h and ReconnectCover.h coordinate screen changes. Keep new screens covered through reconfiguration. Attachment can request wake. Validate both protected and unprotected flows.
- PrivacyCover.h, MenuClock.h and CurtainActions.h draw the cover and its controls. LocalAuthentication owns the password prompt. Never collect a password in app UI. On timeout or failure return to black. On system lock or sleep hand off to macOS. Test stale authentication replies.
- WakeSource.h and the input handlers distinguish physical activity from synthetic events. Preserve the no-Input-Monitoring design and test both wake and idle detection. AlertEyes.h and Mask.h render the menu bar eyes.

## Automation

CLI arguments are validated in Commands.h and handled on the main run loop in CommandServer.h. The opt-in link is managed by CLIInstall.h. App Intents call the same handler through IntentBridge.h without needing a link or a subprocess. The five native actions are listed in Automation.md. Keep show on the normal wake path. Stopping Stay Awake must never reveal the desktop.

# Validation and installation

Run from the repository root on a Mac with a desktop session and full Xcode. The scripts use temporary directories and write build products under build/.

```sh
./scripts/build.sh
./scripts/run-tests.sh
./scripts/run-tests.sh awake-session command intents duration until
./scripts/run-tests.sh authentication auth curtain attachment-auth guard-integration
./scripts/run-tests.sh helper-connection helper-timeout helper-transport guard-integration cover-handoff
codesign --verify --deep --strict build/Occulter.app
build/Occulter.app/Contents/Helpers/occulter --help
```

The second command runs the full suite. The next three commands run focused subsets. The tests compile the same app source into isolated fixtures. The awake-session fixture runs with Foundation alone. The command fixture exercises automation without constructing a menu. The helper-connection fixture launches itself as a stand-in child to check both argument forms, heartbeat traffic, overlapping connections and failure handling. The authentication fixture exercises the coordinator with simulated native replies. The auth fixture waits for the real 30-second deadline. The attachment-auth fixture covers replies before and after display restoration. Inspect mocked display, crash and wake coverage before doing anything to a live desktop.

## Live checks

1. Verify the running app path, visible screen and current timer before installing. Never stop a helper or replace a running app during blackout, authentication or recovery. Keep a rollback copy. Preserve the existing session.
2. Build with OCCULTER_SIGN_IDENTITY set to an authorized identity for Shortcuts. The default ad hoc build can be indexed yet fail at execution. Local signing disables timestamps. A public binary needs a separate distribution and notarization process.
3. Verify all five actions in the Shortcuts editor. Run a temporary Stay Awake shortcut with the existing duration when appropriate. Confirm the app remains alive after the system releases its launch lease. Check that ordinary Quit still works.
4. With an operator present, test physical input, synthetic typing, timeout, failed and successful authentication, display attachment and restoration. Get explicit approval before a real crash or lock test. Only the operator authenticates. Report which hardware and OS were actually exercised.

In Settings, show and dismiss a shortcut hint and toggle Stay Awake on Launch to reveal and hide Restore Defaults. Check that the entire Install `occulter` CLI label stays centered beside its switch throughout resizing.

With the Accessibility guide open, try the Hide Screen shortcut and CLI hide command. Both should leave setup open and the screen visible. The CLI should indicate that setup is pending.

Check Block Input While Hidden defaults off. Opening Settings, switching apps and refreshing saved access must never open the permission pane or a macOS prompt. Without access, verify the switch opens the permission list directly and the drag guide tracks its window. Click and move System Settings. Verify the guide stays above it. Switch to another app and check that the guide disappears, the provisional switch turns off and the popover closes without taking focus back. Repeat by clicking the Occulter menu bar icon. The click should dismiss Settings without opening the menu. The next click should open the regular menu. Reopen setup. Hover should pause the card at the top. Pick up the row and release it inside the guide. Check for blank frames, unexpected scaling or fading, shadow changes and duplicate rows. Repeat with Escape, then drag across the window boundary and check that System Settings accepts the file. Verify that the shadow stays visible through the float and after cancellation. Check Reduce Motion and close System Settings. The switch should turn off while the Occulter popover stays open. Repeat using the guide’s close button. Closing the Occulter popover itself must dismiss its guide, stop polling and show the switch turning off before the popover fades away. Test two starting states separately. Verify in System Settings that Occulter is absent for the first test and listed with its switch off for the second. A failed trust check alone cannot distinguish them. Have the operator drop the running app into the list without touching the system switch. Record whether it turns on automatically and whether the guide closes after access is granted. On macOS 27.2.1, dropping Occulter enabled the system switch and the guide detected access in both cases. Confirm permission persists after relaunch. With the popover visible and blocking enabled, switch access off in System Settings. Check that the Occulter switch turns off without refocusing the app. Check that the grant instruction appears below Block Input While Hidden without moving the switch. Restore access and verify the switch follows and the instruction disappears. Repeat with blocking explicitly disabled and verify it stays off. With blocking requested but access switched off, verify the global shortcut still hides normally, authentication is unchanged and no permission message appears under the shortcut. Repeat the input checks below with blocking on. Verify physical keys, clicks and scrolling wake without reaching the window, scripted input still arrives, and the authentication controls remain usable. Test cancel and reblank, then turn off blocking and remove temporary access.

In a disposable input window, compare visible and hidden System Events keystrokes, key codes and a multi-character string. Verify delivery and unexpected wakes separately. Check that a physical letter still requests authentication after the initial fade.

For protected Hide Screen, verify quick shortcut release stays black in both modes. During the first 650 ms, physical input should be intercepted with blocking on and may reach the app with blocking off. It should not trigger wake. After a second, test a click and a modified shortcut in a harmless window during active automation. Check both a quick release and a two-second hold of the shortcut modifiers in both modes. Neither release should wake the screen. A new tap of Shift alone after settling should wake. Repeat after cancelling authentication. Record whether input reached the test window separately from whether the prompt appeared.

With approval for live sleep and lock checks, verify system sleep ends Hide Screen. During a password grace period, waking directly to the desktop is expected. With immediate locking, expect only the macOS prompt. Verify temporary Stay Awake ends, an explicit Always selection resumes, and input blocking stops. Display sleep alone should preserve the cover until authentication or system handoff.

Check the Stay Awake menu with a custom 45-minute session. Until should align with Off when no preset is checked. Keep the pointer over Stay Awake as the submenu opens and check that the timer stays white. Move into the submenu, then out into empty space, and verify that the countdown stays subdued through the next timer update. Return to the parent by mouse or keyboard and check that the timer matches its highlight.

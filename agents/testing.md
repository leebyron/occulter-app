# Building and testing Occulter

## Build from source

On a Mac with a desktop session, select full Xcode as the active developer directory. The default build targets the host architecture and requires macOS 13 or later.

```sh
git clone https://github.com/leebyron/occulter-app.git
cd occulter-app
./scripts/build.sh
./scripts/run-tests.sh
open build/Occulter.app
```

The first build or fixture run downloads the pinned Sparkle binary archive from GitHub into build/. scripts/sparkle.sh checks its SHA-256. The app embeds the framework, its signed helpers and the license. Run `./scripts/run-tests.sh update status-menu cli-settings` to exercise staging, menu visibility, stale clicks, restart routing and the preference without starting an updater.

To cross-compile for Intel, run `OCCULTER_ARCH=x86_64 ./scripts/build.sh`. Live testing has been on Apple silicon. Native Intel hardware and macOS 13 still need validation. See [Release from a tag](#release-from-a-tag) for packaging both architectures.

For regular use, quit the test copy while the screen is visible and move Occulter.app into Applications before enabling login or Terminal integration.

### Signing for Shortcuts

Use full Xcode for Swift and App Intents metadata extraction. For local testing with a team signature, set `OCCULTER_SIGN_IDENTITY` to an authorized signing identity before running `./scripts/build.sh`. An ad hoc build can appear in the action library and still fail at execution. Run `./scripts/run-tests.sh command intents auth duration until` for isolated checks.

## Run focused checks

Run from the repository root. The scripts use temporary directories and write build products under `build/`.

```sh
./scripts/run-tests.sh awake-session command intents status-menu duration until shortcut cli-settings
./scripts/run-tests.sh authentication auth curtain attachment-auth guard-integration
./scripts/run-tests.sh helper-connection helper-timeout helper-transport guard-integration cover-handoff
codesign --verify --deep --strict build/Occulter.app
build/Occulter.app/Contents/Helpers/occulter --help
```

The first three commands run focused subsets. Use `./scripts/run-tests.sh` without arguments for the full suite. The tests compile the same app source into isolated fixtures. The test archive supplies production components by default. Fixtures that substitute system APIs import the corresponding implementation after defining the substitutes. The awake-session fixture runs with Foundation alone. The command fixture exercises automation without constructing a menu. The status-menu fixture uses a stand-in status item to exercise the presenter independently. The shortcut fixture simulates Carbon registration to check replacement, rollback, launch retries and saved choices without claiming a global shortcut. The cli-settings fixture checks the recorder and settings layout with a stand-in selection. The duration and until fixtures send actions through the menu items and check session state and presentation together. The display and panel fixtures compile DarkDisplay.m with synthetic display APIs. The guard and reconnect fixtures exercise DisplayHelper.m with inherited pipes and simulated lock actions. The display-recovery fixture checks serialization, backoff and retry limits with a simulated restore operation. The helper-connection fixture launches itself as a stand-in child to check both argument forms, heartbeat traffic, overlapping connections and failure handling. The authentication fixture exercises the coordinator with simulated native replies. The auth fixture waits for the real 30-second deadline. The attachment-auth fixture covers replies before and after display restoration. Inspect mocked display, crash and wake coverage before doing anything to a live desktop.

The proximity fixture simulates cloud pairing, model replies, selection invalidation, cancellation, signal loss, input suppression and protected wake without accessing Bluetooth. The cli-settings fixture covers device selection, duplicate names, authentication modes and row alignment.

## Localization

The app follows the macOS language preference and falls back to English. Edit the matching files in each `.lproj` directory under `app/Resources`. Use `Localizable.strings` for the app and Shortcuts actions, `AppShortcuts.strings` for spoken phrases and `InfoPlist.strings` for permission prompts. The build also copies the English permission descriptions into Info.plist.

Translate menu headings and choices as independent labels. Preserve format specifiers, the command placeholder in `Install %@ CLI` and Shortcuts tokens such as `${duration}`. Shared command errors use the English message as the translation key at the Shortcuts bridge. Terminal output stays in English.

Run `./scripts/run-tests.sh localization status-menu cli-settings intents` for French, German, and Spanish layouts, matching keys and placeholders, English behavior and action routing. The localization fixture sets the language only for its own temporary app. For a signed release, also check the five actions in Shortcuts and try the spoken phrases with Siri in each language.

## Proximity performance

With a watch selected and both features off, verify that the app scans only while Settings is open. Open, dismiss and reopen the device list. Switch between two nearby devices and back. Fresh dots should retain their colors and stale readings should still expire. With a feature enabled, verify the filter expands while Settings is visible and returns to the selected device when Settings closes. Check that enabling both shares a single scan and that disabling the last active option stops scanning while retaining the watch. Device type lookups during setup are separate from scanning.

With Bluetooth already approved, compare isolated instances of the same monitor with scanning disabled, with the peer key unavailable and with the production filter. Match the time windows and device. Count all callbacks, matching callbacks, longest signal gap and CPU time. Include a pairing refresh during the measurement. Compare matched readings and nearby status before accepting a CPU reduction. Verify that switching devices replaces the filter and that clearing the selection stops scanning. Keep device identifiers out of logs.

For proc_pid_rusage, convert the user and system time deltas with mach_timebase_info before dividing by elapsed nanoseconds. Report CPU as a percentage of one core. App CPU does not measure Bluetooth radio or daemon energy.

## Live checks

With the operator present, confirm that opening Settings on a fresh install does not ask for Bluetooth. Verify Select Device fills the Walking Away Device control. Click it and allow access. The pane should remain open, show Looking… and open the device list. Choose a device, verify Hide Screen After is unchanged and then select Walking Away without a second setup. Test denial and verify the next click opens Bluetooth privacy settings. With a saved device and Bluetooth access undetermined or denied, launch and open Settings. Expect no prompt, no device, Walking Away off and After Being Away reset to Always. Also test a powered-off radio with permission retained. Select Hide Screen After → Walking Away with Stay Awake on. Verify that the permission prompt is followed by Settings showing Looking… in place of the picker. The picker should open automatically with watches first, then phones, then unknown devices. Confirm that identified Macs, Apple TVs, iPads and iPods are absent. Choose None to clear the selection and check that After Being Away returns to Always. Check that the first list and a refresh have the same ordering and labels for reachable devices. Verify that an Apple Watch name containing a nonbreaking space has no extra suffix. Close Settings during lookup and verify it stays closed. Changing either popup then clicking the desktop should dismiss Settings. No device hint should appear by the shortcut. Test denial, grant, duplicate names, device selection, and relaunch. With Stay Awake on and Walking Away selected, walk away after establishing a nearby signal and time the hide. Check that a brief dip followed by steady readings around −70 dBm keeps the screen visible. Compare sitting with your watch behind your back, standing a few feet away and leaving the room. Expect a hide only after five consecutive two-second intervals with median signal below −75 dBm and a further weak reading. Block advertisements for ten seconds and restore a nearby signal. Verify the screen stays visible. Repeat for 15 seconds and expect a hide. Keep typing past 15 seconds of silence, then stop. Check that the screen stays visible while typing and hides about three seconds after the last input without another nearby reading. Repeat with a return before input stops and verify the screen stays visible.

Check every eligible device has a leading dot, including duplicate names. None and Refresh Devices should have no dot. Check the selected device has a checkmark on the right. Check the tooltip only over the left dot region in both the popup and open list. Verify green Nearby, yellow Distant, red Away and gray No signal. Check that only readings older than three seconds show an age after the dBm value. Verify short and long names, keyboard and mouse selection, and dismissal without selection. With After Being Away, compare immediate manual wake, walking away while already hidden, returning before wake, and turning off Bluetooth while hidden. Only the first should skip the prompt. With While Away, the first and third should skip it. Also hide via Walking Away, return and immediately touch the trackpad after the first strong reading. Verify the screen stays dark until input and then opens without a prompt. Wake before the watch returns and verify the prompt closes and the desktop appears on return. Repeat after choosing Hide Screen in the prompt and verify the screen stays dark. Clear the device and verify both conditional choices are disabled and Always is selected. Repeat with Always and Never and verify the existing timer deadline survives. Confirm Stay Awake off disables automatic hiding.

1. Verify the running app path, visible screen and current timer before installing. Never stop a helper or replace a running app during blackout, authentication or recovery. Keep a rollback copy. Preserve the existing session.
2. Build with OCCULTER_SIGN_IDENTITY set to an authorized identity for Shortcuts. The default ad hoc build can be indexed yet fail at execution. Local signing disables timestamps. A public binary needs a separate distribution and notarization process.
3. Verify all five actions in the Shortcuts editor. Run a temporary Stay Awake shortcut with the existing duration when appropriate. Confirm the app remains alive after the system releases its launch lease. Check that ordinary Quit still works.
4. With an operator present, test physical input, synthetic typing, timeout, failed and successful authentication, display attachment and restoration. Get explicit approval before a real crash or lock test. Only the operator authenticates. Report which hardware and OS were actually exercised.

In Settings, verify at native resolution that the white X, the center of the Looking… spinner and both dropdown arrow tips share a pixel column. Check long translations expand the panel while keeping the three controls aligned and preserving label clearance. Show and dismiss a shortcut hint. Toggling Stay Awake on Launch should leave the panel height unchanged. Check that the entire Install `occulter` CLI label stays centered beside its switch throughout resizing.

With the Accessibility guide open, try the Hide Screen shortcut and CLI hide command. Both should leave setup open and the screen visible. The CLI should indicate that setup is pending.

Check Block Input While Hidden defaults off. Opening Settings, switching apps and refreshing saved access must never open the permission pane or a macOS prompt. Without access, verify the switch opens the permission list directly and the drag guide tracks its window. Click and move System Settings. Verify the guide stays above it. Switch to another app and check that the guide disappears, the provisional switch turns off and the popover closes without taking focus back. Repeat by clicking the Occulter menu bar icon. The click should dismiss Settings without opening the menu. The next click should open the regular menu. Reopen setup. Hover should pause the card at the top. Pick up the row and release it inside the guide. Check for blank frames, unexpected scaling or fading, shadow changes and duplicate rows. Repeat with Escape, then drag across the window boundary and check that System Settings accepts the file. Verify that the shadow stays visible through the float and after cancellation. Check Reduce Motion and close System Settings. The switch should turn off while the Occulter popover stays open. Repeat using the guide’s close button. Closing the Occulter popover itself must dismiss its guide, stop polling and show the switch turning off before the popover fades away. Test two starting states separately. Verify in System Settings that Occulter is absent for the first test and listed with its switch off for the second. A failed trust check alone cannot distinguish them. Have the operator drop the running app into the list without touching the system switch. Record whether it turns on automatically and whether the guide closes after access is granted. On macOS 27.2.1, dropping Occulter enabled the system switch and the guide detected access in both cases. Confirm permission persists after relaunch. With the popover visible and blocking enabled, switch access off in System Settings. Check that the Occulter switch turns off without refocusing the app. Check that the grant instruction appears below Block Input While Hidden without moving the switch. Restore access and verify the switch follows and the instruction disappears. Repeat with blocking explicitly disabled and verify it stays off. With blocking requested but access switched off, verify the global shortcut still hides normally, authentication is unchanged and no permission message appears under the shortcut. Repeat the input checks below with blocking on. Verify physical keys, clicks and scrolling wake without reaching the window, scripted input still arrives, and the authentication controls remain usable. Test cancel and reblank, then turn off blocking and remove temporary access.

In a disposable input window, compare visible and hidden System Events keystrokes, key codes and a multi-character string. Verify delivery and unexpected wakes separately. Check that a physical letter still requests authentication after the initial fade.

For protected Hide Screen, verify quick shortcut release stays black in both modes. During the first 650 ms, physical input should be intercepted with blocking on and may reach the app with blocking off. It should not trigger wake. After a second, test a click and a modified shortcut in a harmless window during active automation. Check both a quick release and a two-second hold of the shortcut modifiers in both modes. Neither release should wake the screen. A new tap of Shift alone after settling should wake. Repeat after cancelling authentication. Record whether input reached the test window separately from whether the prompt appeared.

With approval for live sleep and lock checks, verify system sleep ends Hide Screen. During a password grace period, waking directly to the desktop is expected. With immediate locking, expect only the macOS prompt. Verify temporary Stay Awake ends, an explicit Always selection resumes, and input blocking stops. Display sleep alone should preserve the cover until authentication or system handoff.

Compare Hide Screen, About Occulter… and Until with adjacent native rows on Ventura and current macOS, in light and dark appearances. Check left edges with and without a checkmark, row spacing, and the shortcut, version and time contrast against Settings… and Quit. Leave the pointer still and arrow between native and custom rows. Check that only the focused row is highlighted and that the selection color matches. Move the pointer back across the rows, then open the Until editor. The time should stay in place and share the title baseline.

On Ventura and current macOS, open the menu with both checks off. Keep the duration submenu open while toggling Stay Awake on, off, and on again. Compare Hide Screen and About with Settings… and Until with Off after each change and after reopening. The shortcut, version and focused row background should keep the same distance from the menu’s right edge. Check the countdown against the chevron with a running timer, both focused and unfocused. Watch a final zero for clipping along its right edge.

Check the Stay Awake menu with a custom 45-minute session. Until should align with Off when no preset is checked. Keep the pointer over Stay Awake as the submenu opens and check that the timer stays white. Move into the submenu, then out into empty space, and verify that the countdown stays subdued through the next timer update. Return to the parent by mouse or keyboard and check that the timer matches its highlight.

## Release from a tag

The repository runner `occulter-mac` runs as a login service under
`~/Library/OcculterActions`. Keep this Mac awake, logged in and unlocked with
Xcode, Rosetta, gh, the Developer ID Application certificate and the existing
`lune-notary` Keychain profile available. Use `./svc.sh status` there to check it.
Keep GitHub approval required for all external fork contributors. Never approve
untrusted code for this runner or add a pull request trigger to the release job.

Run **Release Occulter** manually on main for native fixtures and ad hoc packaging
of both architectures. Locally use `./scripts/package.sh`. Packaging uses /usr/bin/python3 and a temporary virtual environment with hash-pinned dmgbuild dependencies. Open each DMG in Finder and check the arrow points from Occulter to Applications. Check both copied
CLIs and signatures. A dry run signs both DMGs and appcasts with a disposable key. These feeds are only for packaging tests. Intel runs through Rosetta here. Check display hardware on
a real Intel Mac separately.

Before tagging, fetch tags and run the same settings review as the release workflow on the committed candidate.

```sh
git fetch origin --tags
previous=$(gh release view --repo leebyron/occulter-app --json tagName --jq .tagName)
./scripts/check-settings-schema.sh "$previous"
git log --oneline "$previous"..HEAD
git diff --stat "$previous" HEAD
git diff "$previous" HEAD -- app scripts/build.sh
```

If settings, their behavior or defaults changed, increment `settingsSchemaVersion` in `app/Settings/Settings.h`. The check flags changes to Settings, preference keys, startup, sessions, input, authentication, menus and build defaults when the schema stays the same. For cosmetic changes or unrelated fixes, review the diff and put `Settings-Review: unchanged` in the final trailer block of the commit you tag. A separate review commit works too (`git commit --allow-empty -m "Review settings for release" -m "Settings-Review: unchanged"`). Rerun the check before tagging. Earlier acknowledgments do not carry forward. A missing or decreasing schema blocks release even with acknowledgment.

Write the GitHub release notes in `releases/<tag>.md` (for example, `releases/v0.126.md`). Review the full range above, including changes already on main. Lead with what changed for users, use the menu's wording, and mention any steps users need to take. Keep the notes concise and leave out internal work. GitHub supplies the title. Commit the notes with the reviewed candidate. The workflow checks for nonblank notes before signing and publishes that file as the release body.

For a final release push a new `vMAJOR.MINOR` or `vMAJOR.MINOR.PATCH` tag
on a reviewed commit already on main as leebyron. Use increasing versions
without leading zeros. Other v-number tags fail validation. The tag supplies the
marketing version. The build number is 120 plus the workflow run number.
The workflow signs both executables with hardened runtime and timestamps,
notarizes and staples each app, then signs, notarizes and staples its disk image. Gatekeeper checks both the image and the app copied from it. The temporary ZIP is only for submission to Apple.
The release signer uses the Sparkle Keychain account `com.leebyron.occulter` on this Mac. Keep a secure backup separate from the repo. Confirm `build/sparkle-2.10.1/bin/generate_keys --account com.leebyron.occulter -p` matches SUPublicEDKey and authorize sign_update for unattended use before tagging. Do not generate a replacement key for an existing release.

After stapling, package.sh signs and verifies each final DMG and its appcast. The workflow publishes both versioned DMGs, SHA256SUMS, appcast-arm64.xml and appcast-x86_64.xml together. Each build reads its architecture’s feed from GitHub Releases at `releases/latest/download/appcast-ARCH.xml`. The enclosure must point to the matching DMG under its immutable version tag. After publication, fetch both latest feeds and verify their signatures, build numbers and DMG lengths. Check a previous Sparkle-enabled build on a disposable Mac. Wait for Restart to Update, confirm it disappears throughout hiding and authentication, then restart from the visible desktop and verify the new build. Releases predating Sparkle need one manual upgrade.
Inspect any draft left after an upload failure before retrying. Never replace
published assets. Check the website redirects after publication. Compare the published body from `gh release view "$tag" --json body --jq .body` with the committed notes.

The final step updates `website/public/version.txt` on main after publication. Fast-forward your clean checkout and [verify the website build and About label](website.md) on the follow-up commit. If this step fails, check the live release first. Repair just the version file on current main using the latest published tag and push it. Never republish the release to retry the website update.

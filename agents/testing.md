# Validation and installation

Run from the repository root on a Mac with a desktop session and full Xcode. The scripts use temporary directories and write build products under build/.

```sh
./scripts/build.sh
./scripts/run-tests.sh
./scripts/run-tests.sh command intents duration until
codesign --verify --deep --strict build/Occulter.app
build/Occulter.app/Contents/Helpers/occulter --help
```

The second command runs the full suite. The third is a focused alternative. The tests compile the same app source into isolated fixtures. The authentication fixture waits for the real 30-second deadline. Inspect mocked display, crash and wake coverage before doing anything to a live desktop.

## Live checks

1. Verify the running app path, visible screen and current timer before installing. Never stop a helper or replace a running app during blackout, authentication or recovery. Keep a rollback copy. Preserve the existing session.
2. Build with OCCULTER_SIGN_IDENTITY set to an authorized identity for Shortcuts. The default ad hoc build can be indexed yet fail at execution. Local signing disables timestamps. A public binary needs a separate distribution and notarization process.
3. Verify all five actions in the Shortcuts editor. Run a temporary Stay Awake shortcut with the existing duration when appropriate. Confirm the app remains alive after the system releases its launch lease. Check that ordinary Quit still works.
4. With an operator present, test physical input, synthetic typing, timeout, failed and successful authentication, display attachment and restoration. Get explicit approval before a real crash or lock test. Only the operator authenticates. Report which hardware and OS were actually exercised.

In Settings, show and dismiss a shortcut hint and toggle Stay Awake on Launch to reveal and hide Restore Defaults. Check that the entire Install `occulter` CLI label stays centered beside its switch throughout resizing.

Check the Stay Awake menu with a custom 45-minute session. Until should align with Off when no preset is checked. Keep the pointer over Stay Awake as the submenu opens and check that the timer stays white. Move into the submenu, then out into empty space, and verify that the countdown stays subdued through the next timer update. Return to the parent by mouse or keyboard and check that the timer matches its highlight.

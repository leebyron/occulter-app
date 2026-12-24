# Shortcuts and the command line

You can use Occulter in Apple Shortcuts without installing the CLI.

## Shortcuts

### Keep your Mac awake for 90 minutes with the screen dark

1. Open **Shortcuts** on your Mac, create a shortcut, and search for **Occulter** in the action library.
2. Add **Stay Awake** and set **Duration** to **90 minutes**.
3. Add **Hide Screen** as the next action.
4. Name the shortcut **Work in the Dark** and click ▶ to run it.

Move the mouse or press a key to see the desktop again. The timer keeps running. When it ends, normal sleep settings resume. The timer won’t turn the screen back on.

## Terminal

In Occulter, open **Settings…** and turn on **Install `occulter` CLI**. Try `occulter status`. If your shell can’t find the command, use `~/.local/bin/occulter status` instead.

### Run the same 90-minute example

```sh
occulter awake 1h30m && occulter hide
```

## Quick reference

| What you want to do | Shortcuts action | Terminal command |
| --- | --- | --- |
| Stay awake for 30 minutes | **Stay Awake** → 30 minutes | `occulter awake 30m` |
| Stay awake until 5:30 PM | **Stay Awake Until** → 5:30 PM | `occulter until 17:30` |
| Add 15 minutes to a timer | **Extend Stay Awake** → 15 minutes | `occulter extend 15m` |
| Stay awake indefinitely | **Stay Awake** → leave **Duration** empty | `occulter awake forever` |
| Allow sleep without revealing the screen | **Stop Staying Awake** | `occulter stop` |
| Hide the screen | **Hide Screen** | `occulter hide` |
| Show the screen | — | `occulter show` |
| Turn Stay Awake off or resume your last setting | — | `occulter toggle` |
| Check the current timer and screen state | — | `occulter status` |

- **Timers** accept whole minutes from 1 minute to 24 hours. You can extend a running timer up to 24 hours remaining.
- **Stay Awake Until** uses local time. If the time has passed, Occulter uses tomorrow.
- **Hide Screen** keeps an existing timer. If Stay Awake is off, Occulter keeps your Mac awake temporarily until you show the screen again.

## Check the result in a script

```sh
occulter status --json
```

After `occulter show`, complete any authentication prompt on the Mac. The command can succeed before the desktop is visible. Check these fields in the JSON response from `status`.

- `covered` is `false` once Occulter has revealed the desktop.
- `awake` is `true` when Occulter is keeping your Mac awake.
- `temporaryAwake` is `true` when hiding the screen turned on Stay Awake temporarily. To start a timer, use `occulter awake 30m` instead of `extend`.

See the [user guide](Guide.md) for authentication and input settings.

# occulter.app

The [homepage](https://occulter.app) is plain HTML and CSS. The native Download menu works with JavaScript off. A separate script turns it into a direct link for macOS browsers that explicitly report arm or x86 through User-Agent Client Hints. Direct links name the chip for screen readers without showing a hover tooltip. MacIntel alone leaves both options visible. Known non-Mac visitors get Releases instead. Test both choices with the keyboard and Escape, denied hints, and iPad desktop mode.

Cloudflare Workers Builds publishes pushes to `main` that change files under `website/` after the website tests pass. Check the Cloudflare build status on the GitHub commit before assuming the change is live.

From this directory, run `node --test` and `wrangler dev` with Node and Wrangler 4 installed. For Wrangler 4.110, use `wrangler dev --compatibility-date 2026-07-15` to match its bundled runtime. See [website operations](../agents/website.md) for deployment and redirect counts.

The homepage uses [Fraunces](fraunces-OFL.txt) for the Occulter wordmark and system type for the tagline and body. The self-hosted variable font contains only the letters in “Occulter”. To regenerate it, use FontTools with Brotli on `@fontsource-variable/fraunces@5.3.2/files/fraunces-latin-full-normal.woff2` with `pyftsubset` options `--text=Occulter --flavor=woff2 --name-IDs='*' --output-file=public/fraunces.woff2`. Embed the full license from `fraunces-OFL.txt` in the font’s name table (ID 13, Windows Unicode, en-US).

The icon is a 512px export of the app artwork. To regenerate the halo, the standard AppKit arrow, the 36 eclipse poses and the four menu eye transitions on a Mac, run `./optimize.sh` on a Mac with FFmpeg and libwebp after building the app. Commit the optimized files. Normal deploys only need Node and Wrangler. The poses use the menu bar drawing code. Respect reduced motion and keep the download link independent of animation.

Wrangler runs `node build.mjs` before serving or publishing. It hashes each asset and rewrites references in CSS and HTML. Only the hashed files get a year of immutable caching. The homepage revalidates and uses [no-transform](https://developers.cloudflare.com/web-analytics/get-started/) to prevent automatic beacon injection. Download counters run separately in the Worker.

The build puts the published tag from `public/version.txt` directly in the About Occulter row. The release workflow updates that file on `main` after publication, triggering the same Cloudflare build as any other website change. The demo loads its wallpaper immediately. Scrolling controls playback only.

The menu preview runs when at least half of it is visible. Move the pointer into it or tap the eyes to take over. Tab to the eyes and check that they show the hover background without an outline. Hover over Stay Awake or use the right arrow to open the duration choices. Tab through the main menu and use the arrow keys in each submenu. Focused rows should use the same blue highlight as hover, without an outline.

On a touchscreen, tap the label of Stay Awake or Hide Screen After. Check that the row turns blue, its checkmark toggles and its submenu opens. Tap the row again to reverse the checkmark while keeping the choices open. Tap just the chevron to view choices without toggling. Tap another row after four seconds and check that autoplay resumes five seconds after the last tap. Keyboard or mouse interaction should cancel that countdown. With reduced motion enabled, the menu should remain under manual control.

Choose 5m and check that Hide Screen After offers only Walking Away, 1 min and Off as enabled choices. Choose Always to enable every delay. Choose 5 min under Hide Screen After. For each parent row, hover and click twice without moving the mouse. Its submenu should stay open as the checkmark moves to Off and back to the previous choice. Select a choice with the mouse or keyboard. Its highlight should blink off and back on once before the submenu closes. With reduced motion enabled, it should close immediately. Autoplay should choose 1h, then Walking Away, close the menu and darken the screen. With a mouse, choose Walking Away and leave the pointer still inside the preview for ten seconds. This simulates leaving without using Bluetooth. Try Hide Screen from Off and with a timer running. Move the pointer or tap the dark screen to wake it. The illustrated Touch ID check finishes on its own. It never requests credentials or changes the Mac. Check both manual and automatic playback, including with reduced motion enabled.

Keep the [privacy policy](public/privacy.html) in sync with app data handling and redirect counts. It is a static page with no scripts.

The five questions below the homepage story use native HTML disclosures. With JavaScript disabled, check that Space and Enter toggle each question independently and that the answers fit on a narrow screen.

## What the app does

Occulter suppresses idle display sleep and renders black. It lowers the backlight where hardware permits. The desktop session remains unlocked. Avoid calling the cover a system lock or promising the panel powers off.

[Apple’s Lock Screen settings](https://support.apple.com/guide/mac-help/mh11784/mac) govern when display sleep leads to a password prompt. Desktop agents vary. [Claude Cowork](https://support.claude.com/en/articles/14128542-let-claude-use-your-computer-in-cowork) documents limits on clicking and typing while locked. [ChatGPT Computer Use](https://learn.chatgpt.com/docs/computer-use) offers an opt-in locked-use mode on macOS. Background tasks that never touch the desktop may not need Occulter.

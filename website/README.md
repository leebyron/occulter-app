# occulter.app

The [homepage](https://occulter.app) is plain HTML and CSS. A small script animates the eyes and points non-Mac visitors to the release notes. The Mac download also works with JavaScript off.

From this directory, run `node --test` and `wrangler dev` with Node and Wrangler 4 installed. For Wrangler 4.110, use `wrangler dev --compatibility-date 2026-07-15` to match its bundled runtime. See [website operations](../agents/website.md) for deployment and redirect counts.

The icon is a 512px export of the app artwork. To regenerate the halo, the standard AppKit arrow, the 36 eclipse poses and the four menu eye transitions on a Mac, run the command at the top of [render.m](render.m) from this directory after building the app. The poses use the menu bar drawing code. Respect reduced motion and keep the download link independent of animation.

The menu preview runs when at least half of it is visible. Move the pointer into it or tap the eyes to take over. Toggle Stay Awake, choose Hide Screen, then move the pointer or tap the dark screen. The illustrated Touch ID check finishes on its own. It never requests credentials or changes the Mac. Check both manual and automatic playback, including with reduced motion enabled.

## What the app does

Occulter suppresses idle display sleep and renders black. It lowers the backlight where hardware permits. The desktop session remains unlocked. Avoid calling the cover a system lock or promising the panel powers off.

[Apple’s Lock Screen settings](https://support.apple.com/guide/mac-help/mh11784/mac) govern when display sleep leads to a password prompt. Desktop agents vary. [Claude Cowork](https://support.claude.com/en/articles/14128542-let-claude-use-your-computer-in-cowork) documents limits on clicking and typing while locked. [ChatGPT Computer Use](https://learn.chatgpt.com/docs/computer-use) offers an opt-in locked-use mode on macOS. Background tasks that never touch the desktop may not need Occulter.

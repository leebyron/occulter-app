# Working on Occulter

Start with the [user guide](README.md). The macOS app and website share this repo and deploy independently.

- [Architecture and behavior](agents/architecture.md) maps the menu app, display helper, timers, authentication and commands.
- [Building and testing](agents/testing.md) covers local validation, signing and live checks.
- [Website operations](agents/website.md) covers the Worker, DNS and redirect counts.

Keep user-facing language consistent with the menu. Internal Shade names predate Occulter. Preserve the lowercase bundle identifier and the existing preference keys. Update docs and tests with behavior changes. Keep credentials, signed bundles, local logs, recovery records and screenshots of real desktops out of Git.

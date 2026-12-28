# Working on Occulter

Start with the [introduction](README.md) and [user guide](Guide.md). The macOS app and website share this repo and deploy independently.

- [Architecture and behavior](agents/architecture.md) maps the menu app, display helper, timers, authentication and commands.
- [Building and testing](agents/testing.md) covers local validation, signing and live checks.
- [Website operations](agents/website.md) covers the Worker, DNS and redirect counts.

Increment `settingsSchemaVersion` in `app/Settings/Settings.h` when adding or removing settings or changing their behavior or defaults, including changes outside the Settings UI. Cosmetic changes and unrelated fixes need no bump. Before tagging, follow the [settings review](agents/testing.md#release-from-a-tag). Only acknowledge unchanged settings after reviewing the diff.

For every app release, [write and verify the release notes](agents/testing.md#release-from-a-tag). Review all changes since the last published release and commit `releases/<tag>.md` before tagging.

Keep user-facing language consistent with the menu. Preserve the lowercase bundle identifier and the existing preference keys. Update docs and tests with behavior changes. Keep credentials, signed bundles, local logs, recovery records and screenshots of real desktops out of Git.

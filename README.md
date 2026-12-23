# What's Next

A tiny, native macOS menu bar calendar app that stays out of the way until you have something coming up.

Extracted and stripped down from [Tinycast](https://github.com/okbytes/tinycast)'s Calendar feature to stay focused, low-resource, and low-maintenance.

## What it does

- **Auto-hiding menu bar**: Disappears completely when nothing is upcoming today (reopen the app from Finder or Spotlight anytime to open Settings).
- **Compact display**: With titles, shows compact clock time when an hour or more away (`10a`, `10:30a`), exact minutes under an hour (`49m`), `Now` at start, and `-25m` (count down) or `+25m` (count up) while in progress — with 18-char capped titles (`Standup · 10a`) or a minimal calendar glyph anchor in time-only mode (`10:00 AM`, `49m`, `-25m`).
- **Show titles & in-progress style**: Binary **Show titles** switch (great for published free/busy calendars), **Count down (`-25m`) / Count up (`+25m`)** option, and a native **Day starts at** time picker (default **6:00 AM**, DST-safe).
- **Click for today's schedule**: Compact time ranges (`10:00–10:30 AM`) for today's remaining events, **Dismiss** (with **Restore Dismissed**), and click-to-open in Calendar.app (series-level for recurring events).
- **Zero polling**: Reloads EventKit only on coalesced `.EKEventStoreChanged`, wake, day rollover, time-zone/clock changes, or calendar toggles — and sleeps its single timer directly to the next visible transition, event boundary, or midnight rollover instead of ticking every minute.

## Requirements

- Apple Silicon Mac (`arm64`) running macOS 15.0 or later.
- For building from source: Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), and an Apple Development signing identity (update `DEVELOPMENT_TEAM` in `project.yml` if building under another team).

## Build, test & release

```sh
# Run pure-Foundation model tests
./scripts/run-tests.sh

# Generate Xcode project, build team-signed Dev copy & install ~/Applications/What's Next Dev.app
./scripts/install-dev.sh
```

Or generate and open in Xcode:

```sh
xcodegen generate
open WhatsNext.xcodeproj
```

### Signed & notarized releases

Release builds sign with `Developer ID Application`, secure timestamp, and Hardened Runtime (with `com.apple.security.personal-information.calendars` so TCC prompts work on fresh Macs):

```sh
# Build, verify signature/entitlements, notarize, staple, re-verify zip, tag & publish to GitHub Releases
./scripts/release.sh 0.1.0

# Install or update ~/Applications/What's Next.app from GitHub Releases on any Mac
./scripts/install.sh

# Or on a Mac without a checkout:
gh api repos/okbytes/whats-next/contents/scripts/install.sh \
  -H "Accept: application/vnd.github.raw" | bash
```

## License

AGPL-3.0-or-later (derived from [Tinycast](https://github.com/okbytes/tinycast), modified 2026-12-22). See [LICENSE](LICENSE).

# What's Next

A tiny, native macOS menu bar calendar app that stays out of the way until you have something coming up.

Extracted and stripped down from [Tinycast](https://github.com/okbytes/tinycast)'s Calendar feature to stay focused, low-resource, and low-maintenance.

## What it does

- **Auto-hiding menu bar**: Disappears completely when nothing is upcoming today (reopen the app from Finder or Spotlight anytime to open Settings).
- Timed events marked **Free** appear alongside busy events. Canceled, declined, and all-day events stay hidden.
- **Compact display** shows the start time (`10:00 AM`, `1:30 PM`), then minutes until start (`49m`), then time remaining (`-25m`). Time-only labels use a standalone @, an hourglass, and a filled play triangle inside an outlined circle. Titled labels use two spaces (`Standup  10:00 AM`).
- **Settings** include a **Show titles** switch and a **Day starts at** time picker (default **6:00 AM**, DST-safe).
- **Click for today's schedule**: Compact time ranges (`10:00–10:30 AM`) for today's remaining events, click-to-open in Calendar.app (series-level for recurring events), and **Reload Calendars** to nudge macOS to sync calendar sources.
- **Zero polling**: Reloads EventKit only on coalesced `.EKEventStoreChanged`, wake, day rollover, time-zone/clock changes, or calendar toggles — and sleeps its single timer directly to the next visible transition, event boundary, or midnight rollover instead of ticking every minute.

## Requirements

- Apple Silicon Mac (`arm64`) running macOS 15.0 or later.
- For building from source: Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), and an Apple Development signing identity (update `DEVELOPMENT_TEAM` in `project.yml` if building under another team).

## Build, test & release

```sh
# Run pure-Foundation model tests
./scripts/run-tests.sh

# Generate Xcode project, build team-signed Dev copy & install /Applications/What's Next Dev.app
./scripts/install-dev.sh
```

Or generate and open in Xcode:

```sh
xcodegen generate
open WhatsNext.xcodeproj
```

### Signed & notarized releases

If the team’s Developer ID Application identity is missing from the local keychain, the release script uses Xcode’s cloud-managed signing. Sign in to Xcode with a team account that has permission to use it.

Release builds sign with `Developer ID Application`, secure timestamp, and Hardened Runtime (with `com.apple.security.personal-information.calendars` so TCC prompts work on fresh Macs), and notarize using an App Store Connect Team API key configured in `~/.config/apple-notary/config` (`NOTARY_KEY_ID`, `NOTARY_ISSUER`, plus `AuthKey_<KEY_ID>.p8`, or via `NOTARY_KEY` / `NOTARY_KEY_ID` / `NOTARY_ISSUER`):

```sh
# Build, verify signature/entitlements, notarize, staple, re-verify zip, tag & publish to GitHub Releases
./scripts/release.sh 0.1.0

# Install or update /Applications/What's Next.app from GitHub Releases on any Mac
./scripts/install.sh

# Or into ~/Applications, for a Mac where /Applications is managed
./scripts/install-user.sh

# Or on a Mac without a checkout:
gh api repos/okbytes/whats-next/contents/scripts/install.sh \
  -H "Accept: application/vnd.github.raw" | bash
```

## License

AGPL-3.0-or-later (derived from [Tinycast](https://github.com/okbytes/tinycast), modified 2026-12-22). See [LICENSE](LICENSE).

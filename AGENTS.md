# What's Next

Tiny, native macOS 15+ (`arm64`, Swift 6) menu bar calendar app extracted from Tinycast's Calendar feature. SwiftUI + AppKit + EventKit, zero third-party dependencies. `WhatsNext.xcodeproj` is generated from `project.yml` via `xcodegen generate`.

Built primarily for Brett's work Mac (published free/busy calendar) and personal Mac — keep it small, low-resource, and low-maintenance. Avoid adding frameworks, custom recurrence engines, updater daemons, or extra settings unless real-world use justifies them.

## Commands

- Model tests (pure Foundation): `./scripts/run-tests.sh`
- Build & install Dev (`/Applications/What's Next Dev.app`, `com.okbytes.whats-next.dev`): `./scripts/install-dev.sh`
- Clean up Dev when finished (after installing a release, or when testing ends): quit it, then delete only `/Applications/What's Next Dev.app`. Otherwise Spotlight shows two near-identical apps and both can add a menu bar item. Keep its defaults and Calendar grant so the next `install-dev.sh` picks up where it left off.
- Regenerate Xcode project after adding/removing files or editing `project.yml`: `xcodegen generate`
- Verify Release signature & entitlements: `./scripts/verify-signature.sh <path-to-.app>`
- Cut signed, notarized GitHub release (only when asked): `./scripts/release.sh [version]`
- Install/update from the latest release into `/Applications`: `./scripts/install.sh`
- Work-Mac install/update into `~/Applications`, since `/Applications` is managed there: `gh api repos/okbytes/whats-next/contents/scripts/install-user.sh -H "Accept: application/vnd.github.raw" | bash`

## Product decisions

- **Auto-hiding menu bar:** `MenuBarExtra(isInserted:)` reads stored `AppModel.showsMenuBarItem` (`access != .granted || menuBarEvent != nil`). Hidden completely when nothing is upcoming today; reopening the app from Finder/Spotlight opens Settings.
- **Menu bar display:**
  - No colored calendar dot in the menu bar.
  - Binary **Show titles** toggle (no `"Busy"` heuristics).
  - Title cap is `18` characters (`…`) with two spaces before the timing (`Standup  10:00 AM`, `Standup  49m`, `Standup  -25m`).
  - `>= 60m` out: locale clock matching macOS (`10:00 AM`, `1:30 PM`; `14:00` in 24-hour locales).
  - `<= 59m` out: exact minutes (`59m`…`1m`).
  - Time-only (or blank title) uses `at` for clock time, `hourglass` for upcoming minutes, and `play.circle` during meetings. That label is one rendered image and needs `NSImage.isTemplate = true`; SwiftUI's `.renderingMode(.template)` never reaches the status item, so the text draws black.
  - Active meetings count down immediately with a narrow hyphen prefix (`-25m`, `-1.5h`).
- **Dropdown menu:** Today's remaining events only (plus imminent 30-min cross-midnight grace). In-progress events sit under **Now**, the rest under the day header. Each row is a native two-line item (title, then time range as the subtitle; time only when titles are off) with a filled calendar-color dot. Click opens `ical://ekevent/…` (series-level for recurring events). Commands are plain text without icons: **Reload Calendars** (triggers `EKEventStore.refreshSourcesIfNecessary()` + local reload), **Settings…**, **Quit** (not "Quit What's Next").
- **Settings window:** One native `Form` + `.formStyle(.grouped)`; no custom cards, materials, or nested scroll areas. Order: calendar access (only when missing), preferences (**Show titles**, **Day starts at** via `.stepperField`, default `6:00 AM`, honest `SMAppService` **Launch at login** with `.requiresApproval` handling), then one section per calendar account, then the version footer. Fixed `400pt` width, vertically resizable up to the exact content height so no dead space appears. Content scrolls under the standard title bar (`.fullSizeContentView`; do not make the title bar transparent, rows then collide with the title). The hosting controller lives inside a plain container controller because SwiftUI otherwise resets the window's size limits. Window released on close.
- **App icon:** `WhatsNext/AppIcon.icon` (Icon Composer, flat SVG layers): Calendar's red now line with the next event block below it. macOS supplies the mask, glass, and dark/tinted variants.

## Architecture & invariants

- **`WhatsNext/Model/` stays pure Foundation** so `./scripts/run-tests.sh` compiles the shipped model directly. EventKit stays inside `WhatsNext/Service/CalendarStore.swift`.
- **Zero polling:** `CalendarStore` reloads only on 300ms-debounced `.EKEventStoreChanged`, wake, day rollover, time-zone/clock changes, calendar toggles, permission grant, or manual **Reload Calendars**. `MeetingClock` sleeps directly to `MenuBarSummary.nextUpdateDate(...)` and stops completely when unauthorized.
- **Fetch window & DST:** Fetches today plus 30-min midnight grace, normalizing tomorrow's midnight through `startOfDay` (tested against `America/New_York` DST and `America/Santiago` midnight DST).
- **Event filtering & identity:** Include timed events marked Free. Exclude canceled, all-day, declined, and `end <= start` intervals. Anything 23 hours or longer counts as all-day, because published free/busy calendars send all-day events as timed midnight-to-midnight blocks. Deterministic sort `(start, end, id)`. Occurrence ID incorporates `start` so recurring instances and rescheduled occurrences get distinct IDs.
- **Signing & notarization:** Team `P4RDBS9676` (`Apple Development` for Debug so TCC Calendar grants survive rebuilds; `Developer ID Application` + `--timestamp` + Hardened Runtime for Release). `WhatsNext.entitlements` must keep `com.apple.security.personal-information.calendars` alongside `NSCalendarsFullAccessUsageDescription`. `release.sh` authenticates with an App Store Connect Team API key from `~/.config/apple-notary/config` (or `NOTARY_KEY` / `NOTARY_KEY_ID` / `NOTARY_ISSUER`; optional `NOTARY_PROFILE` override), avoiding Keychain so releases work with the screen locked.
- **Baseline shipped:** `v0.1.0` published on GitHub Releases and installed on the work Mac (660 KB bundle / 318 KB binary, ~15 MB idle footprint, 0 idle wakeups).

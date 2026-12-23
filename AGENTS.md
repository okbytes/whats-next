# What's Next

Tiny, native macOS 15+ (`arm64`, Swift 6) menu bar calendar app extracted from Tinycast's Calendar feature. SwiftUI + AppKit + EventKit, zero third-party dependencies. `WhatsNext.xcodeproj` is generated from `project.yml` via `xcodegen generate`.

Built primarily for Brett's work Mac (published free/busy calendar) and personal Mac — keep it small, low-resource, and low-maintenance. Avoid adding frameworks, custom recurrence engines, updater daemons, or extra settings unless real-world use justifies them.

## Commands

- Model tests (pure Foundation): `./scripts/run-tests.sh`
- Build & install Dev (`~/Applications/What's Next Dev.app`, `com.okbytes.whats-next.dev`): `./scripts/install-dev.sh`
- Regenerate Xcode project after adding/removing files or editing `project.yml`: `xcodegen generate`
- Verify Release signature & entitlements: `./scripts/verify-signature.sh <path-to-.app>`
- Cut signed, notarized GitHub release (only when asked): `./scripts/release.sh [version]`
- Work-Mac install/update: `gh api repos/okbytes/whats-next/contents/scripts/install.sh -H "Accept: application/vnd.github.raw" | bash`

## Product decisions

- **Auto-hiding menu bar:** `MenuBarExtra(isInserted:)` reads stored `AppModel.showsMenuBarItem` (`access != .granted || menuBarEvent != nil`). Hidden completely when nothing is upcoming today; reopening the app from Finder/Spotlight opens Settings (which also shows **Restore Dismissed** when anything is dismissed).
- **Menu bar display:**
  - No colored calendar dot in the menu bar.
  - Binary **Show titles** toggle (no `"Busy"` heuristics).
  - Title cap is `18` characters (`…`) with `·` separator.
  - With titles, `>= 60m` out: compact clock dropping `:00` on whole hours (`10a`, `10:30a`, `2p`; `14:00` in 24-hour locales).
  - `<= 59m` out: exact minutes (`59m`…`1m`).
  - Time-only (or blank title): anchored with monochrome SF Symbol `calendar` + `10:00 AM`, `49m`, `Now`, `-25m`, or `+25m`.
  - **Count up in progress** toggle (defaults off): countdown (`Now` for first 5 min, then `-25m`…`-1m`, `-1.5h` when `>1h` left) vs count up (`Now` for first minute, then `+1m`…`+59m`, `+1h`/`+1.5h` `>=1h`). Brett is evaluating both on his work Mac.
- **Dropdown menu:** Today's remaining events only (plus imminent 30-min cross-midnight grace), click opens `ical://ekevent/…` (series-level for recurring events), **Quit** (not "Quit What's Next").
- **Settings window:** Fixed `400pt` width (not horizontally draggable), vertically resizable up to the exact height of all calendars (`contentMaxSize.height` clamped via `.onGeometryChange` so no dead space appears below the list), internally scrollable **Calendars** card, native `.stepperField` time picker for **Day starts at** (`dayStartMinutes`, default `6:00 AM`, no subtext), honest `SMAppService` **Launch at login** (handles `.requiresApproval` with Open Login Items + Cancel), version footer at bottom, window released on close.

## Architecture & invariants

- **`WhatsNext/Model/` stays pure Foundation** so `./scripts/run-tests.sh` compiles the shipped model directly. EventKit stays inside `WhatsNext/Service/CalendarStore.swift`.
- **Zero polling:** `CalendarStore` reloads only on 300ms-debounced `.EKEventStoreChanged`, wake, day rollover, time-zone/clock changes, calendar toggles, or permission grant. `MeetingClock` sleeps directly to `MenuBarSummary.nextUpdateDate(...)` and stops completely when unauthorized.
- **Fetch window & DST:** Fetches today plus 30-min midnight grace, normalizing tomorrow's midnight through `startOfDay` (tested against `America/New_York` DST and `America/Santiago` midnight DST).
- **Event filtering & identity:** Excludes canceled, explicitly `.free`, all-day, declined, and `end <= start` intervals. Deterministic sort `(start, end, id)`. Occurrence ID incorporates `start` so rescheduled occurrences intentionally reappear if previously dismissed. Dismissals prune against live unfinished agenda events.
- **Signing & notarization:** Team `P4RDBS9676` (`Apple Development` for Debug so TCC Calendar grants survive rebuilds; `Developer ID Application` + `--timestamp` + Hardened Runtime for Release). `WhatsNext.entitlements` must keep `com.apple.security.personal-information.calendars` alongside `NSCalendarsFullAccessUsageDescription`. `release.sh` auto-detects `whats-next` / `tinycast` / `netnewslist-notary` notarytool profiles.
- **Baseline shipped:** `v0.1.0` published on GitHub Releases and installed on the work Mac (660 KB bundle / 318 KB binary, ~15 MB idle footprint, 0 idle wakeups).

# What's Next

A tiny, native macOS menu bar calendar app built for published free/busy calendars where every event is titled `"Busy"`.

Extracted and stripped down from [Tinycast](https://github.com/okbytes/tinycast)'s Calendar feature.

## What it does

- **Glanceable menu bar**: Shows `at 10:00 AM` when >1 hr away, `in 15 min` within an hour, `Now` for the first 5 min, and `25 min left` while in progress — with `.monospacedDigit()` so neighboring icons never jitter.
- **Title modes**: **Hide "Busy"** (default — drops `"Busy"` and blank ICS titles while keeping real titles on other calendars), **Time Only**, or **Show Titles**.
- **Day start marker**: Set **Day Starts At** (default **6:00 AM**, DST-safe) so late-night hours stay quiet instead of showing `in 11 hr 22 min` for tomorrow morning's first block.
- **Click for schedule**: Compact time ranges (`10:00–10:30 AM`) grouped by Today & Tomorrow, calendar-colored dots, **Dismiss** (with **Restore Dismissed**), and click-to-open in Calendar.app.
- **Zero polling**: EventKit `.EKEventStoreChanged` + wake notifications + one minute-aligned timer.

## Build & run (macOS)

Requires Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
# Run pure-Foundation model tests
./scripts/run-tests.sh

# Generate Xcode project & install ~/Applications/What's Next Dev.app
./scripts/install-dev.sh
```

Or generate and open in Xcode:

```sh
xcodegen generate
open WhatsNext.xcodeproj
```

## License

AGPL-3.0 (derived from Tinycast). See [LICENSE](LICENSE).

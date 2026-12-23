// Agenda, fetch intervals, deterministic ordering, occurrence IDs, compact clock/countdown,
// remaining vs elapsed in-progress timers, time-only icon anchoring, day start minutes & DST,
// dismissal pruning, nextUpdateDate scheduling, title capping, time ranges, day groups.
import Foundation

@main
@MainActor
struct CalendarTests {
    static var failures = 0
    static var passes = 0

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    static let nyCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    static let cal24: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()

    static func main() {
        fetchIntervalsAndDST()
        agendaFilteringAndDeterministicTies()
        upcomingAgendaScope()
        occurrenceIdentity()
        compactClockFormatting()
        countdownRemainingAndElapsed()
        menuBarDisplayAndAnchoring()
        menuBarWindowAndDismissal()
        dismissalPruning()
        menuBarDayStartMinutesAndDST()
        nextUpdateScheduling()
        compactTimeRangesAnd24Hour()
        dayBucketsAndGroups()

        print("\(passes)/\(passes + failures) passed")
        if failures > 0 { exit(1) }
    }

    static func fetchIntervalsAndDST() {
        let now = date(year: 2026, month: 8, day: 23, hour: 15, minute: 30)
        let interval = MenuBarSummary.fetchInterval(from: now, calendar: calendar)
        expect(
            interval
                == DateInterval(
                    start: date(year: 2026, month: 8, day: 23, hour: 0),
                    end: date(year: 2026, month: 8, day: 24, hour: 0, minute: 30)),
            "fetchInterval covers today plus 30-minute midnight grace")

        let springNow = nyCalendar.date(
            from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let springInterval = MenuBarSummary.fetchInterval(from: springNow, calendar: nyCalendar)!
        expect(
            springInterval.duration == 23 * 3600 + 30 * 60
                && nyCalendar.component(.day, from: springInterval.end) == 9
                && nyCalendar.component(.hour, from: springInterval.end) == 0
                && nyCalendar.component(.minute, from: springInterval.end) == 30,
            "spring-forward fetchInterval ends at 00:30 the next day (23.5 hr)")

        let fallNow = nyCalendar.date(
            from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
        let fallInterval = MenuBarSummary.fetchInterval(from: fallNow, calendar: nyCalendar)!
        expect(
            fallInterval.duration == 25 * 3600 + 30 * 60
                && nyCalendar.component(.day, from: fallInterval.end) == 2
                && nyCalendar.component(.hour, from: fallInterval.end) == 0
                && nyCalendar.component(.minute, from: fallInterval.end) == 30,
            "fall-back fetchInterval ends at 00:30 the next day (25.5 hr)")

        var santiago = Calendar(identifier: .gregorian)
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!
        santiago.locale = Locale(identifier: "en_US")
        let santiagoNoon = santiago.date(
            from: DateComponents(year: 2026, month: 9, day: 6, hour: 12))!
        let santiagoInterval = MenuBarSummary.fetchInterval(from: santiagoNoon, calendar: santiago)!
        let santiagoEndComps = santiago.dateComponents(
            [.day, .hour, .minute], from: santiagoInterval.end)
        expect(
            santiagoEndComps.day == 7 && santiagoEndComps.hour == 0 && santiagoEndComps.minute == 30,
            "midnight-DST fetchInterval still ends at 00:30 the next day instead of 01:30")

        let santiagoNextWake = MenuBarSummary.nextUpdateDate(
            from: [], now: santiagoNoon, dayStartMinutes: 360, calendar: santiago)!
        let santiagoWakeComps = santiago.dateComponents(
            [.day, .hour, .minute], from: santiagoNextWake)
        expect(
            santiagoWakeComps.day == 7 && santiagoWakeComps.hour == 0
                && santiagoWakeComps.minute == 0,
            "midnight-DST nextUpdateDate wakes at 00:00 the next day instead of 01:00")
    }

    static func agendaFilteringAndDeterministicTies() {
        let events = [
            event(id: "late", start: 60),
            event(id: "long-early", start: 0, minutes: 120),
            event(id: "short-early-b", start: 0, minutes: 30),
            event(id: "short-early-a", start: 0, minutes: 30),
            event(id: "allday", start: 30, isAllDay: true),
            event(id: "declined", start: 30, isDeclined: true),
            event(id: "zero", start: 10, minutes: 0),
            event(id: "invalid", start: 20, minutes: -15)
        ]
        let agenda = MenuBarSummary.agenda(from: events, now: at(0))
        expect(
            agenda.map(\.id) == ["short-early-a", "short-early-b", "long-early", "late"],
            "agenda keeps timed, valid, not-declined events in deterministic start/end/id order")

        let reversedAgenda = MenuBarSummary.agenda(from: events.reversed(), now: at(0))
        expect(
            reversedAgenda.map(\.id) == agenda.map(\.id),
            "identical start and end times tie-break deterministically regardless of input order")

        let over = event(id: "over", start: 0, minutes: 30)
        expect(
            MenuBarSummary.agenda(from: [over], now: at(30)).isEmpty,
            "an event leaves the agenda the moment it ends")
        expect(
            MenuBarSummary.agenda(from: [over], now: at(29)).map(\.id) == ["over"],
            "an in-progress event stays")
    }

    static func upcomingAgendaScope() {
        let todayAfternoon = event(
            id: "today", starting: date(year: 2026, month: 8, day: 23, hour: 15))
        let afterMidnight = event(
            id: "midnight", starting: date(year: 2026, month: 8, day: 24, hour: 0, minute: 15))
        let tomorrowMorning = event(
            id: "tomorrow", starting: date(year: 2026, month: 8, day: 24, hour: 9))

        let atNoon = date(year: 2026, month: 8, day: 23, hour: 12)
        expect(
            MenuBarSummary.upcomingAgenda(
                from: [todayAfternoon, afterMidnight, tomorrowMorning], now: atNoon,
                calendar: calendar
            ).map(\.id) == ["today"],
            "upcomingAgenda shows only today's events and excludes tomorrow")

        let at2350 = date(year: 2026, month: 8, day: 23, hour: 23, minute: 50)
        expect(
            MenuBarSummary.upcomingAgenda(
                from: [todayAfternoon, afterMidnight, tomorrowMorning], now: at2350,
                calendar: calendar
            ).map(\.id) == ["midnight"],
            "upcomingAgenda includes an imminent cross-midnight event within 30 minutes")
    }

    static func occurrenceIdentity() {
        let monday = date(year: 2026, month: 8, day: 24, hour: 10)
        let tuesday = date(year: 2026, month: 8, day: 25, hour: 10)
        let rescheduled = date(year: 2026, month: 8, day: 24, hour: 14)

        let id1 = MeetingEvent.makeOccurrenceID(eventID: "series-1", start: monday)
        let id2 = MeetingEvent.makeOccurrenceID(eventID: "series-1", start: tuesday)
        let idMoved = MeetingEvent.makeOccurrenceID(eventID: "series-1", start: rescheduled)

        expect(id1 != id2, "recurring occurrences on different days get distinct IDs")
        expect(
            id1 != idMoved,
            "rescheduling an occurrence changes its ID so a prior dismissal does not hide the new time"
        )
    }

    static func compactClockFormatting() {
        expect(
            MenuBarSummary.compactClock(
                date(year: 2026, month: 8, day: 23, hour: 10, minute: 0), calendar: calendar)
                == "10a",
            "whole-hour AM drops :00 (10a)")
        expect(
            MenuBarSummary.compactClock(
                date(year: 2026, month: 8, day: 23, hour: 10, minute: 30), calendar: calendar)
                == "10:30a",
            "non-zero minutes keep minutes (10:30a)")
        expect(
            MenuBarSummary.compactClock(
                date(year: 2026, month: 8, day: 23, hour: 14, minute: 0), calendar: calendar)
                == "2p",
            "whole-hour PM drops :00 (2p)")
        expect(
            MenuBarSummary.compactClock(
                date(year: 2026, month: 8, day: 23, hour: 12, minute: 0), calendar: calendar)
                == "12p",
            "noon formats as 12p")
        expect(
            MenuBarSummary.compactClock(
                date(year: 2026, month: 8, day: 23, hour: 0, minute: 0), calendar: calendar)
                == "12a",
            "midnight formats as 12a")
        expect(
            MenuBarSummary.compactClock(
                date(year: 2026, month: 8, day: 23, hour: 0, minute: 5), calendar: calendar)
                == "12:05a",
            "five past midnight pads minutes (12:05a)")
        expect(
            MenuBarSummary.compactClock(
                date(year: 2026, month: 8, day: 23, hour: 14, minute: 0), calendar: cal24)
                == "14:00",
            "24-hour locale formats compact clock as HH:mm")
    }

    static func countdownRemainingAndElapsed() {
        let start = date(year: 2026, month: 8, day: 23, hour: 10, minute: 0)
        let meeting = event(id: "standup", starting: start, minutes: 30)

        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(-90 * 60), calendar: calendar) == "10a",
            "more than an hour out shows compact clock time (10a)")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(-60 * 60), calendar: calendar) == "10a",
            "exactly an hour out stays on compact clock time (10a)")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(-59 * 60), calendar: calendar) == "59m",
            "59 minutes out enters minute countdown (59m)")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(-49 * 60), calendar: calendar) == "49m",
            "49 minutes out reads as 49m")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(-1), calendar: calendar) == "1m",
            "partial minute before start rounds up to 1m")

        // Remaining (count down): Now for first 5 min, then -25m .. -1m.
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start, inProgressMode: .remaining, calendar: calendar) == "Now",
            "remaining mode at start reads Now")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(299), inProgressMode: .remaining,
                calendar: calendar) == "Now",
            "remaining mode stays Now during first 5 minutes")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(300.05), inProgressMode: .remaining,
                calendar: calendar) == "-25m",
            "remaining mode at 5m+50ms reads -25m")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(5 * 60 + 45),
                inProgressMode: .remaining, calendar: calendar) == "-25m",
            "remaining mode stays aligned to minute boundaries")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(6 * 60 + 0.05),
                inProgressMode: .remaining, calendar: calendar) == "-24m",
            "remaining mode steps down to -24m at 6m+50ms")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(29 * 60 + 0.05),
                inProgressMode: .remaining, calendar: calendar) == "-1m",
            "remaining mode final minute reads -1m")

        // Elapsed (count up): Now for first minute, then +1m .. +29m.
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(59), inProgressMode: .elapsed,
                calendar: calendar) == "Now",
            "elapsed mode reads Now during the first minute")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(60.05), inProgressMode: .elapsed,
                calendar: calendar) == "+1m",
            "elapsed mode reads +1m after one minute")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(25 * 60 + 0.05),
                inProgressMode: .elapsed, calendar: calendar) == "+25m",
            "elapsed mode reads +25m at 25 minutes in")

        // Long 2-hour block uses compact fuzzy hours in both remaining and elapsed modes.
        let twoHour = event(id: "block", starting: start, minutes: 120)
        expect(
            MenuBarSummary.countdown(
                for: twoHour, now: start.addingTimeInterval(30 * 60), inProgressMode: .remaining,
                calendar: calendar) == "-1.5h",
            "long block remaining reads -1.5h")
        expect(
            MenuBarSummary.countdown(
                for: twoHour, now: start.addingTimeInterval(60 * 60 + 0.05),
                inProgressMode: .elapsed, calendar: calendar) == "+1h",
            "long block elapsed at 60m reads +1h")
        expect(
            MenuBarSummary.countdown(
                for: twoHour, now: start.addingTimeInterval(75 * 60 + 0.05),
                inProgressMode: .elapsed, calendar: calendar) == "+1.5h",
            "long block elapsed at 75m reads +1.5h")
    }

    static func menuBarDisplayAndAnchoring() {
        let start = date(year: 2026, month: 8, day: 23, hour: 10, minute: 0)
        let standup = event(id: "standup", title: "Standup", starting: start, minutes: 30)
        let blank = event(id: "blank", title: "   ", starting: start, minutes: 30)

        // Titles ON: no icon, no preposition.
        let distantTitled = MenuBarSummary.menuBarDisplay(
            for: standup, now: start.addingTimeInterval(-90 * 60), showTitles: true,
            calendar: calendar)
        expect(
            distantTitled == MenuBarDisplay(text: "Standup · 10a", showsIcon: false),
            "titled distant display uses compact clock without icon")

        let soonTitled = MenuBarSummary.menuBarDisplay(
            for: standup, now: start.addingTimeInterval(-49 * 60), showTitles: true,
            calendar: calendar)
        expect(
            soonTitled == MenuBarDisplay(text: "Standup · 49m", showsIcon: false),
            "titled upcoming display omits 'in' and icon")

        let inProgressTitled = MenuBarSummary.menuBarDisplay(
            for: standup, now: start.addingTimeInterval(5 * 60 + 0.05), showTitles: true,
            inProgressMode: .remaining, calendar: calendar)
        expect(
            inProgressTitled == MenuBarDisplay(text: "Standup · -25m", showsIcon: false),
            "titled in-progress countdown reads Standup · -25m")

        // Titles OFF (time-only): calendar icon anchor + "10:00 AM" / "49m" / "Now" / "-25m" / "+25m".
        let distantTimeOnly = MenuBarSummary.menuBarDisplay(
            for: standup, now: start.addingTimeInterval(-90 * 60), showTitles: false,
            calendar: calendar)
        expect(
            distantTimeOnly.showsIcon && normalizeSpace(distantTimeOnly.text) == "10:00 AM",
            "time-only distant display anchors with icon and '10:00 AM'")

        let afternoon = event(
            id: "pm", title: "", starting: start.addingTimeInterval(3 * 3600 + 45 * 60), minutes: 30)
        let pmDisplay = MenuBarSummary.menuBarDisplay(
            for: afternoon, now: start, showTitles: true, calendar: calendar)
        expect(pmDisplay.showsIcon && normalizeSpace(pmDisplay.text) == "1:45 PM",
            "blank title uses the full afternoon clock")
        expect(
            MenuBarSummary.menuBarDisplay(
                for: afternoon, now: start, showTitles: false, calendar: cal24
            ) == MenuBarDisplay(text: "13:45", showsIcon: true),
            "time-only display respects the 24-hour clock")

        let soonTimeOnly = MenuBarSummary.menuBarDisplay(
            for: standup, now: start.addingTimeInterval(-49 * 60), showTitles: false,
            calendar: calendar)
        expect(
            soonTimeOnly == MenuBarDisplay(text: "49m", showsIcon: true),
            "time-only upcoming display anchors with icon and '49m'")

        let inProgressTimeOnly = MenuBarSummary.menuBarDisplay(
            for: standup, now: start.addingTimeInterval(25 * 60 + 0.05), showTitles: false,
            inProgressMode: .elapsed, calendar: calendar)
        expect(
            inProgressTimeOnly == MenuBarDisplay(text: "+25m", showsIcon: true),
            "time-only elapsed display anchors with icon and '+25m'")

        // Blank title with showTitles ON falls back to anchored time-only display.
        let blankDisplay = MenuBarSummary.menuBarDisplay(
            for: blank, now: start.addingTimeInterval(-49 * 60), showTitles: true,
            calendar: calendar)
        expect(
            blankDisplay == MenuBarDisplay(text: "49m", showsIcon: true),
            "blank title falls back to anchored time-only display")

        // Title cap is 18 characters.
        expect(MenuBarSummary.titleCap == 18, "titleCap is 18 characters")
        let long = String(repeating: "a", count: MenuBarSummary.titleCap + 5)
        let capped = MenuBarSummary.title(long)
        expect(
            capped.count == 18 && capped.hasSuffix("…"),
            "long titles cap at 18 characters with an ellipsis")
    }

    static func menuBarWindowAndDismissal() {
        let morning = date(year: 2026, month: 8, day: 23, hour: 10)
        let first = event(
            id: "first", starting: date(year: 2026, month: 8, day: 23, hour: 10, minute: 15))
        let second = event(id: "second", starting: date(year: 2026, month: 8, day: 23, hour: 11))

        expect(
            MenuBarSummary.event(
                from: [first, second], now: morning, dayStartMinutes: 360, calendar: calendar)?.id
                == "first",
            "earliest undismissed event today wins")
        expect(
            MenuBarSummary.event(
                from: [first, second], now: morning, dayStartMinutes: 360, dismissed: ["first"],
                calendar: calendar)?.id == "second",
            "dismissing the first hands off to the next")
        expect(
            MenuBarSummary.event(
                from: [first], now: morning, dayStartMinutes: 360, dismissed: ["first"],
                calendar: calendar) == nil,
            "dismissing the only event clears the menu bar")

        let overnight = event(
            id: "overnight", starting: date(year: 2026, month: 8, day: 23, hour: 23, minute: 30),
            minutes: 90)
        let afterMidnight = date(year: 2026, month: 8, day: 24, hour: 0, minute: 15)
        expect(
            MenuBarSummary.event(
                from: [overnight], now: afterMidnight, dayStartMinutes: 360, calendar: calendar)?.id
                == "overnight",
            "an ongoing meeting from yesterday stays in the menu bar after midnight")

        let justBeforeMidnight = date(year: 2026, month: 8, day: 23, hour: 23, minute: 30)
        let midnight = event(id: "midnight", starting: date(year: 2026, month: 8, day: 24, hour: 0))
        expect(
            MenuBarSummary.event(
                from: [midnight], now: justBeforeMidnight, dayStartMinutes: 360, calendar: calendar)?
                .id == "midnight",
            "midnight grace picks up an event 30 minutes across midnight")
        expect(
            MenuBarSummary.event(
                from: [midnight], now: date(year: 2026, month: 8, day: 23, hour: 23, minute: 29),
                dayStartMinutes: 360, calendar: calendar) == nil,
            "31 minutes across midnight stays quiet")
    }

    static func dismissalPruning() {
        let ended = event(
            id: "ended", starting: date(year: 2026, month: 8, day: 23, hour: 9), minutes: 30)
        let active = event(
            id: "active", starting: date(year: 2026, month: 8, day: 23, hour: 11), minutes: 30)
        let at10 = date(year: 2026, month: 8, day: 23, hour: 10)

        let pruned = MenuBarSummary.liveDismissed(
            ["ended", "active", "deleted"], in: [ended, active], now: at10)
        expect(
            pruned == ["active"],
            "liveDismissed drops ended and deleted events while retaining upcoming dismissed ones")
    }

    static func menuBarDayStartMinutesAndDST() {
        let lateNight = date(year: 2026, month: 12, day: 22, hour: 0, minute: 23)
        let midMorning = event(
            id: "midmorning", starting: date(year: 2026, month: 12, day: 22, hour: 11, minute: 45))
        expect(
            MenuBarSummary.event(
                from: [midMorning], now: lateNight, dayStartMinutes: 360, calendar: calendar)
                == nil,
            "at 12:23 AM with 6:00 AM day start, an 11:45 AM event stays out of the menu bar")

        let at729 = date(year: 2026, month: 12, day: 22, hour: 7, minute: 29)
        let at730 = date(year: 2026, month: 12, day: 22, hour: 7, minute: 30)
        expect(
            MenuBarSummary.event(
                from: [midMorning], now: at729, dayStartMinutes: 450, calendar: calendar) == nil,
            "at 7:29 AM with 7:30 AM day start, mid-morning event stays quiet")
        expect(
            MenuBarSummary.event(
                from: [midMorning], now: at730, dayStartMinutes: 450, calendar: calendar)?.id
                == "midmorning",
            "at 7:30 AM the day's events appear")

        let ref = MenuBarSummary.referenceTimeDate(minutes: 450, calendar: nyCalendar)
        expect(
            MenuBarSummary.minutesSinceMidnight(of: ref, calendar: nyCalendar) == 450,
            "referenceTimeDate and minutesSinceMidnight round-trip cleanly")

        let springNoon = nyCalendar.date(
            from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let springSixThirty = MenuBarSummary.dayStartDate(
            for: springNoon, minutes: 6 * 60 + 30, calendar: nyCalendar)
        let springComps = nyCalendar.dateComponents([.day, .hour, .minute], from: springSixThirty)
        expect(
            springComps.day == 8 && springComps.hour == 6 && springComps.minute == 30,
            "dayStartDate stays at 6:30 AM wall-clock on spring-forward DST day")

        let missingTwo = MenuBarSummary.dayStartDate(
            for: springNoon, minutes: 2 * 60, calendar: nyCalendar)
        let missingTwoComps = nyCalendar.dateComponents([.day, .hour, .minute], from: missingTwo)
        expect(
            missingTwoComps.day == 8 && missingTwoComps.hour == 3 && missingTwoComps.minute == 0,
            "missing 2:00 AM on spring-forward resolves forward to 3:00 AM")

        let fallNoon = nyCalendar.date(
            from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
        let fallOne = MenuBarSummary.dayStartDate(
            for: fallNoon, minutes: 60, calendar: nyCalendar)
        let fallOneComps = nyCalendar.dateComponents([.day, .hour, .minute], from: fallOne)
        let fallMidnight = nyCalendar.startOfDay(for: fallNoon)
        expect(
            fallOneComps.day == 1 && fallOneComps.hour == 1
                && fallOne.timeIntervalSince(fallMidnight) == 3600,
            "repeated 1:00 AM on fall-back resolves to the first 1:00 AM occurrence")
    }

    static func nextUpdateScheduling() {
        let nextMidnight = date(year: 2026, month: 8, day: 24, hour: 0)

        expect(
            MenuBarSummary.nextUpdateDate(
                from: [], now: date(year: 2026, month: 8, day: 23, hour: 9), dayStartMinutes: 360,
                calendar: calendar) == nextMidnight,
            "with no events, nextUpdateDate sleeps until midnight")

        let standup = event(
            id: "standup", starting: date(year: 2026, month: 8, day: 23, hour: 10), minutes: 30)
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [standup], now: date(year: 2026, month: 8, day: 23, hour: 1),
                dayStartMinutes: 450, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 7, minute: 30),
            "before dayStartMinutes, sleeps directly until dayStartMinutes (7:30 AM)")

        // Distant event (> 59m away, static "10a"): sleeps straight to 9:01 AM (zero intermediate wakeups).
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [standup], now: date(year: 2026, month: 8, day: 23, hour: 7, minute: 30),
                dayStartMinutes: 360, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 9, minute: 1),
            "distant event showing compact clock sleeps directly until 59m out (9:01 AM)")

        // Within 59 minutes ("49m" at 9:11:00.05): wakes at 9:12:00.
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [standup],
                now: date(year: 2026, month: 8, day: 23, hour: 9, minute: 11)
                    .addingTimeInterval(0.05),
                dayStartMinutes: 360, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 9, minute: 12),
            "within 59m, wakes at the exact next minute boundary")

        // In progress (.remaining): sleeps 5 minutes through Now, then steps per minute.
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [standup],
                now: date(year: 2026, month: 8, day: 23, hour: 10, minute: 0)
                    .addingTimeInterval(0.05),
                dayStartMinutes: 360, inProgressMode: .remaining, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 10, minute: 5),
            "remaining mode sleeps straight through the 5-minute Now phase")
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [standup],
                now: date(year: 2026, month: 8, day: 23, hour: 10, minute: 5)
                    .addingTimeInterval(0.05),
                dayStartMinutes: 360, inProgressMode: .remaining, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 10, minute: 6),
            "remaining mode wakes on the next minute toward end")

        // In progress (.elapsed): wakes at +1m, then +2m, and at half-hour marks after +1h.
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [standup],
                now: date(year: 2026, month: 8, day: 23, hour: 10, minute: 0)
                    .addingTimeInterval(0.05),
                dayStartMinutes: 360, inProgressMode: .elapsed, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 10, minute: 1),
            "elapsed mode wakes at +1m after start")
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [standup],
                now: date(year: 2026, month: 8, day: 23, hour: 10, minute: 1)
                    .addingTimeInterval(0.05),
                dayStartMinutes: 360, inProgressMode: .elapsed, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 10, minute: 2),
            "elapsed mode wakes at +2m")

        let twoHour = event(
            id: "two", starting: date(year: 2026, month: 8, day: 23, hour: 10), minutes: 120)
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [twoHour],
                now: date(year: 2026, month: 8, day: 23, hour: 11, minute: 0)
                    .addingTimeInterval(0.05),
                dayStartMinutes: 360, inProgressMode: .elapsed, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 11, minute: 15),
            "elapsed mode >= 1h wakes at the +1.5h boundary (11:15 AM)")

        // Overlapping short meeting starting/ending during another meeting's Now phase still wakes.
        let meetingA = event(
            id: "a", starting: date(year: 2026, month: 8, day: 23, hour: 10, minute: 0), minutes: 30)
        let meetingB = event(
            id: "b", starting: date(year: 2026, month: 8, day: 23, hour: 10, minute: 1), minutes: 3)
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [meetingA, meetingB],
                now: date(year: 2026, month: 8, day: 23, hour: 10, minute: 0)
                    .addingTimeInterval(0.05),
                dayStartMinutes: 360, inProgressMode: .remaining, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 10, minute: 1),
            "wakes for an overlapping meeting's start during another meeting's Now phase")
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [meetingA, meetingB],
                now: date(year: 2026, month: 8, day: 23, hour: 10, minute: 1)
                    .addingTimeInterval(0.05),
                dayStartMinutes: 360, inProgressMode: .remaining, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 10, minute: 4),
            "wakes for an overlapping meeting's end during another meeting's Now phase")

        // Tomorrow 00:15 event wakes at 23:45 (before midnight).
        let afterMidnightEvent = event(
            id: "m1", starting: date(year: 2026, month: 8, day: 24, hour: 0, minute: 15),
            minutes: 30)
        expect(
            MenuBarSummary.nextUpdateDate(
                from: [afterMidnightEvent],
                now: date(year: 2026, month: 8, day: 23, hour: 22),
                dayStartMinutes: 360, calendar: calendar)
                == date(year: 2026, month: 8, day: 23, hour: 23, minute: 45),
            "a 00:15 event tomorrow wakes at 23:45 for midnight grace")
    }

    static func compactTimeRangesAnd24Hour() {
        let amStart = date(year: 2026, month: 8, day: 23, hour: 10, minute: 0)
        let amEnd = date(year: 2026, month: 8, day: 23, hour: 10, minute: 30)
        expect(
            normalizeSpace(MenuBarSummary.timeRange(start: amStart, end: amEnd, calendar: calendar))
                == "10:00–10:30 AM",
            "shared AM/PM drops the first period marker")

        let noonStart = date(year: 2026, month: 8, day: 23, hour: 11, minute: 30)
        let noonEnd = date(year: 2026, month: 8, day: 23, hour: 12, minute: 30)
        expect(
            normalizeSpace(
                MenuBarSummary.timeRange(start: noonStart, end: noonEnd, calendar: calendar))
                == "11:30 AM–12:30 PM",
            "crossing noon keeps both AM and PM")

        expect(
            normalizeSpace(
                MenuBarSummary.timeRange(start: amStart, end: amStart, calendar: calendar))
                == "10:00 AM",
            "equal start and end formats as a single timestamp")

        let pmStart = date(year: 2026, month: 8, day: 23, hour: 14, minute: 0)
        let pmEnd = date(year: 2026, month: 8, day: 23, hour: 14, minute: 30)
        expect(
            MenuBarSummary.timeRange(start: pmStart, end: pmEnd, calendar: cal24) == "14:00–14:30",
            "24-hour locale formats ranges cleanly without AM/PM artifacts")
    }

    static func dayBucketsAndGroups() {
        let now = date(year: 2026, month: 8, day: 23, hour: 22)
        func day(_ hours: Double) -> MeetingDay {
            MeetingDay(for: now.addingTimeInterval(hours * 3600), now: now, calendar: calendar)
        }
        expect(
            day(1).title(calendar: calendar) == "Today, Aug 23"
                && day(2).title(calendar: calendar) == "Tomorrow, Aug 24"
                && day(48).title(calendar: calendar) == "Tuesday, Aug 25",
            "days format relative when possible, then weekday")

        let agenda = [
            event(id: "a", start: 10 * 60),
            event(id: "b", start: 14 * 60),
            event(id: "c", start: 33 * 60)
        ]
        let groups = MeetingDayGroup.grouping(agenda, now: at(9 * 60), calendar: calendar)
        expect(groups.map { $0.meetings.map(\.id) } == [["a", "b"], ["c"]], "groups split by day")
    }

    // MARK: - Helpers

    static let origin = date(year: 2026, month: 8, day: 23, hour: 0)

    static func at(_ minutes: Int) -> Date {
        origin.addingTimeInterval(TimeInterval(minutes * 60))
    }

    static func date(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func event(
        id: String,
        title: String = "Busy",
        start: Int,
        minutes: Int = 30,
        isAllDay: Bool = false,
        isDeclined: Bool = false
    ) -> MeetingEvent {
        event(
            id: id, title: title, starting: at(start), minutes: minutes,
            isAllDay: isAllDay, isDeclined: isDeclined)
    }

    static func event(
        id: String,
        title: String = "Busy",
        starting: Date,
        minutes: Int = 30,
        isAllDay: Bool = false,
        isDeclined: Bool = false
    ) -> MeetingEvent {
        MeetingEvent(
            id: id,
            title: title,
            start: starting,
            end: starting.addingTimeInterval(TimeInterval(minutes * 60)),
            isAllDay: isAllDay,
            isDeclined: isDeclined,
            calendarColor: nil,
            calendarItemID: id)
    }

    /// ICU uses narrow no-break spaces (U+202F) before AM/PM on modern macOS.
    static func normalizeSpace(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    static func expect(_ condition: Bool, _ message: String, line: Int = #line) {
        if condition {
            passes += 1
        } else {
            failures += 1
            print("FAIL line \(line): \(message)")
        }
    }
}

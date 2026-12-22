// Agenda, countdown/clock formatting, day start (including DST), dismissal, title modes, time ranges, day groups.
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

    static func main() {
        agendaFilteringAndTies()
        countdownAndClockFormatting()
        menuBarWindowAndDismissal()
        menuBarDayStartAndDST()
        titleModesAndCap()
        compactTimeRanges()
        dayBucketsAndGroups()

        print("\(passes)/\(passes + failures) passed")
        if failures > 0 { exit(1) }
    }

    static func agendaFilteringAndTies() {
        let events = [
            event(id: "late", start: 60),
            event(id: "long-early", start: 0, minutes: 120),
            event(id: "short-early", start: 0, minutes: 30),
            event(id: "allday", start: 30, isAllDay: true),
            event(id: "declined", start: 30, isDeclined: true)
        ]
        let agenda = MenuBarSummary.agenda(from: events, now: at(0))
        expect(
            agenda.map(\.id) == ["short-early", "long-early", "late"],
            "agenda is timed, accepted, sorted by start, with shorter events winning ties")

        let over = event(id: "over", start: 0, minutes: 30)
        expect(
            MenuBarSummary.agenda(from: [over], now: at(30)).isEmpty,
            "an event leaves the agenda the moment it ends")
        expect(
            MenuBarSummary.agenda(from: [over], now: at(29)).map(\.id) == ["over"],
            "an in-progress event stays")
    }

    static func countdownAndClockFormatting() {
        let start = date(year: 2026, month: 8, day: 23, hour: 10, minute: 0)
        let meeting = event(id: "standup", starting: start, minutes: 30)

        let distant = MenuBarSummary.countdown(
            for: meeting, now: start.addingTimeInterval(-90 * 60), calendar: calendar)
        expect(
            normalizeSpace(distant) == "at 10:00 AM",
            "more than an hour out shows clock time instead of a long countdown")

        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(-60 * 60), calendar: calendar)
                == "in 1 hr",
            "exactly one hour out reads as in 1 hr")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(-15 * 60), calendar: calendar)
                == "in 15 min",
            "fifteen minutes out reads as in 15 min")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(-1), calendar: calendar) == "in 1 min",
            "a partial minute before start rounds up")
        expect(
            MenuBarSummary.countdown(for: meeting, now: start, calendar: calendar) == "Now",
            "at start reads as Now")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(299), calendar: calendar) == "Now",
            "first five minutes read as Now")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(300.05), calendar: calendar)
                == "25 min left",
            "at 5 min + 50ms into a 30-min block reads as 25 min left (no off-by-one)")
        expect(
            MenuBarSummary.countdown(
                for: meeting, now: start.addingTimeInterval(29 * 60 + 0.05), calendar: calendar)
                == "1 min left",
            "final minute reads as 1 min left")
    }

    static func menuBarWindowAndDismissal() {
        let morning = date(year: 2026, month: 8, day: 23, hour: 10)
        let first = event(id: "first", starting: date(year: 2026, month: 8, day: 23, hour: 10, minute: 15))
        let second = event(id: "second", starting: date(year: 2026, month: 8, day: 23, hour: 11))

        expect(
            MenuBarSummary.event(from: [first, second], now: morning, dayStartHour: 6, calendar: calendar)?.id
                == "first",
            "earliest undismissed event today wins")
        expect(
            MenuBarSummary.event(
                from: [first, second], now: morning, dayStartHour: 6, dismissed: ["first"],
                calendar: calendar)?.id == "second",
            "dismissing the first hands off to the next")
        expect(
            MenuBarSummary.event(
                from: [first], now: morning, dayStartHour: 6, dismissed: ["first"],
                calendar: calendar) == nil,
            "dismissing the only event clears the menu bar")

        let justBeforeMidnight = date(year: 2026, month: 8, day: 23, hour: 23, minute: 30)
        let midnight = event(id: "midnight", starting: date(year: 2026, month: 8, day: 24, hour: 0))
        expect(
            MenuBarSummary.event(
                from: [midnight], now: justBeforeMidnight, dayStartHour: 6, calendar: calendar)?.id
                == "midnight",
            "midnight grace picks up an event 30 minutes across midnight")
        expect(
            MenuBarSummary.event(
                from: [midnight], now: date(year: 2026, month: 8, day: 23, hour: 23, minute: 29),
                dayStartHour: 6, calendar: calendar) == nil,
            "31 minutes across midnight stays quiet")
    }

    static func menuBarDayStartAndDST() {
        let lateNight = date(year: 2026, month: 12, day: 22, hour: 0, minute: 23)
        let midMorning = event(
            id: "midmorning", starting: date(year: 2026, month: 12, day: 22, hour: 11, minute: 45))
        expect(
            MenuBarSummary.event(
                from: [midMorning], now: lateNight, dayStartHour: 6, calendar: calendar) == nil,
            "at 12:23 AM with 6 AM day start, an 11:45 AM event stays out of the menu bar")

        let atSix = date(year: 2026, month: 12, day: 22, hour: 6, minute: 0)
        expect(
            MenuBarSummary.event(
                from: [midMorning], now: atSix, dayStartHour: 6, calendar: calendar)?.id
                == "midmorning",
            "at 6:00 AM the day's events appear")

        let imminent = event(
            id: "imminent", starting: date(year: 2026, month: 12, day: 22, hour: 0, minute: 45))
        expect(
            MenuBarSummary.event(
                from: [imminent], now: lateNight, dayStartHour: 6, calendar: calendar)?.id
                == "imminent",
            "an imminent event within 30 min still shows before day start")

        let running = event(
            id: "running", starting: date(year: 2026, month: 12, day: 22, hour: 0, minute: 0))
        expect(
            MenuBarSummary.event(
                from: [running], now: lateNight, dayStartHour: 6, calendar: calendar)?.id
                == "running",
            "an in-progress event still shows before day start")

        // Spring-forward DST day in America/New_York (2026-03-08: 2:00 AM jumps to 3:00 AM).
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = TimeZone(identifier: "America/New_York")!
        let dstNoon = ny.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
        let dstSix = MenuBarSummary.dayStartDate(for: dstNoon, hour: 6, calendar: ny)
        let comps = ny.dateComponents([.year, .month, .day, .hour, .minute], from: dstSix)
        expect(
            comps.day == 8 && comps.hour == 6 && comps.minute == 0,
            "dayStartDate stays at 6:00 AM wall-clock on spring-forward DST day")
    }

    static func titleModesAndCap() {
        let start = date(year: 2026, month: 8, day: 23, hour: 10)
        let now = start.addingTimeInterval(-15 * 60)
        let busy = event(id: "busy", title: "Busy", starting: start)
        let blank = event(id: "blank", title: "   ", starting: start)
        let standup = event(id: "standup", title: "Standup", starting: start)

        expect(
            MenuBarSummary.label(for: busy, now: now, titleMode: .hideBusy, calendar: calendar)
                == "in 15 min",
            "Hide Busy drops 'Busy'")
        expect(
            MenuBarSummary.label(for: blank, now: now, titleMode: .hideBusy, calendar: calendar)
                == "in 15 min",
            "Hide Busy drops blank/empty ICS titles")
        expect(
            MenuBarSummary.label(for: standup, now: now, titleMode: .hideBusy, calendar: calendar)
                == "Standup • in 15 min",
            "Hide Busy keeps real titles")
        expect(
            MenuBarSummary.label(for: standup, now: now, titleMode: .timeOnly, calendar: calendar)
                == "in 15 min",
            "Time Only drops all titles")
        expect(
            MenuBarSummary.label(for: busy, now: now, titleMode: .showTitles, calendar: calendar)
                == "Busy • in 15 min",
            "Show Titles keeps Busy")

        let long = String(repeating: "a", count: MenuBarSummary.titleCap + 5)
        let capped = MenuBarSummary.title(long)
        expect(capped.count == MenuBarSummary.titleCap && capped.hasSuffix("…"), "long titles are capped")
    }

    static func compactTimeRanges() {
        let amStart = date(year: 2026, month: 8, day: 23, hour: 10, minute: 0)
        let amEnd = date(year: 2026, month: 8, day: 23, hour: 10, minute: 30)
        expect(
            normalizeSpace(MenuBarSummary.timeRange(start: amStart, end: amEnd, calendar: calendar))
                == "10:00–10:30 AM",
            "shared AM/PM drops the first period marker")

        let noonStart = date(year: 2026, month: 8, day: 23, hour: 11, minute: 30)
        let noonEnd = date(year: 2026, month: 8, day: 23, hour: 12, minute: 30)
        expect(
            normalizeSpace(MenuBarSummary.timeRange(start: noonStart, end: noonEnd, calendar: calendar))
                == "11:30 AM–12:30 PM",
            "crossing noon keeps both AM and PM")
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

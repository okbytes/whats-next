import Foundation

enum MenuBarSummary {
    static let titleCap = 24
    static let nextDayGrace: TimeInterval = 30 * 60
    static let maxDayStartHour = 12

    /// Timed, accepted, not-yet-ended events in start order (shorter event wins ties).
    static func agenda(from events: [MeetingEvent], now: Date) -> [MeetingEvent] {
        events
            .filter { !$0.isAllDay && !$0.isDeclined && $0.end > now }
            .sorted {
                if $0.start != $1.start { return $0.start < $1.start }
                return $0.end < $1.end
            }
    }

    /// Earliest undismissed event eligible for the menu bar right now.
    /// Before `dayStartHour`, only in-progress or imminent (<= 30 min) events appear.
    static func event(
        from events: [MeetingEvent],
        now: Date,
        dayStartHour: Int = 6,
        dismissed: Set<MeetingEvent.ID> = [],
        calendar: Calendar = .current
    ) -> MeetingEvent? {
        let dayStart = dayStartDate(for: now, hour: dayStartHour, calendar: calendar)
        let beforeDayStart = now < dayStart

        return agenda(from: events, now: now).first { event in
            guard !dismissed.contains(event.id) else { return false }
            if event.start <= now + nextDayGrace { return true }
            guard !beforeDayStart else { return false }
            return calendar.isDate(event.start, inSameDayAs: now)
        }
    }

    /// DST-safe wall-clock `hour:00` on `now`'s calendar day.
    static func dayStartDate(for now: Date, hour: Int, calendar: Calendar) -> Date {
        let clamped = max(0, min(maxDayStartHour, hour))
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = clamped
        return calendar.date(from: components) ?? calendar.startOfDay(for: now)
    }

    static func title(_ title: String) -> String {
        guard title.count > titleCap else { return title }
        return title.prefix(titleCap - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Shows `at 9:00 AM` when >1 hr away, `in X min` within an hour, `Now` for first 5 min, then `X min left`.
    static func countdown(
        for event: MeetingEvent, now: Date, calendar: Calendar = .current
    ) -> String {
        if now < event.start {
            let delta = event.start.timeIntervalSince(now)
            if delta > 60 * 60 {
                return "at \(clock(event.start, calendar: calendar))"
            }
            return "in \(duration(delta, rounding: .up))"
        }
        if now < event.start.addingTimeInterval(5 * 60) {
            return "Now"
        }
        if now < event.end {
            let remaining = event.end.timeIntervalSince(now)
            return "\(duration(remaining, rounding: .toNearestOrAwayFromZero)) left"
        }
        return "Now"
    }

    static func label(
        for event: MeetingEvent,
        now: Date,
        titleMode: EventTitleMode,
        calendar: Calendar = .current
    ) -> String {
        let timing = countdown(for: event, now: now, calendar: calendar)
        guard let visible = titleMode.visibleTitle(for: event.title) else {
            return timing
        }
        return "\(title(visible)) • \(timing)"
    }

    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(calendar.formatStyle.hour().minute())
    }

    /// Compact range: `10:00–10:30 AM` when sharing AM/PM, `11:30 AM–12:30 PM` across noon.
    static func timeRange(
        start: Date, end: Date, calendar: Calendar = .current
    ) -> String {
        let startText = clock(start, calendar: calendar)
        let endText = clock(end, calendar: calendar)

        for suffix in [calendar.amSymbol, calendar.pmSymbol] where !suffix.isEmpty {
            if startText.hasSuffix(suffix) && endText.hasSuffix(suffix) {
                let stripped = startText
                    .dropLast(suffix.count)
                    .trimmingCharacters(in: .whitespaces)
                return "\(stripped)–\(endText)"
            }
        }
        return "\(startText)–\(endText)"
    }

    private static func duration(
        _ interval: TimeInterval, rounding: FloatingPointRoundingRule
    ) -> String {
        let minutes = max(1, Int((interval / 60).rounded(rounding)))
        guard minutes >= 60 else { return "\(minutes) min" }
        let (hours, remainder) = minutes.quotientAndRemainder(dividingBy: 60)
        return remainder == 0 ? "\(hours) hr" : "\(hours) hr \(remainder) min"
    }
}

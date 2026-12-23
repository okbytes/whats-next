import Foundation

enum InProgressMode: Int, CaseIterable, Identifiable, Sendable {
    case remaining = 0
    case elapsed = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .remaining: "Count down (-25m)"
        case .elapsed: "Count up (+25m)"
        }
    }
}

struct MenuBarDisplay: Equatable, Sendable {
    let text: String
    let showsIcon: Bool
}

enum MenuBarSummary {
    static let titleCap = 18
    static let nextDayGrace: TimeInterval = 30 * 60
    static let nowWindow: TimeInterval = 5 * 60
    static let elapsedNowWindow: TimeInterval = 60
    /// Switch from compact clock (`10a`) to minute countdown (`59m`..`1m`) once <= 59 min away.
    static let minuteCountdownThreshold: TimeInterval = 59 * 60
    static let defaultDayStartMinutes = 6 * 60
    static let maxDayStartMinutes = 24 * 60 - 1

    /// Covers today plus the 30-minute midnight grace into tomorrow.
    /// Normalizes tomorrow's midnight through `startOfDay` so midnight-DST zones
    /// (e.g. `America/Santiago`) do not leak an extra hour.
    static func fetchInterval(from now: Date, calendar: Calendar = .current) -> DateInterval? {
        let start = calendar.startOfDay(for: now)
        guard let rawNextDay = calendar.date(byAdding: .day, value: 1, to: start) else {
            return nil
        }
        let end = calendar.startOfDay(for: rawNextDay).addingTimeInterval(nextDayGrace)
        return DateInterval(start: start, end: end)
    }

    /// Canonical deterministic ordering: earliest start, shorter duration, then occurrence ID.
    static func sorted(_ events: [MeetingEvent]) -> [MeetingEvent] {
        events.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            if $0.end != $1.end { return $0.end < $1.end }
            return $0.id < $1.id
        }
    }

    /// Timed, valid (`end > start`), not-declined, not-yet-ended events in deterministic start order.
    static func agenda(from events: [MeetingEvent], now: Date) -> [MeetingEvent] {
        sorted(events.filter { !$0.isAllDay && !$0.isDeclined && $0.end > $0.start && $0.end > now })
    }

    /// Today's remaining agenda plus any imminent (<= 30 min) cross-midnight event.
    static func upcomingAgenda(
        from events: [MeetingEvent],
        now: Date,
        calendar: Calendar = .current
    ) -> [MeetingEvent] {
        agenda(from: events, now: now).filter { event in
            event.start <= now + nextDayGrace || calendar.isDate(event.start, inSameDayAs: now)
        }
    }

    /// Keeps only dismissals whose occurrences are still live in the agenda.
    static func liveDismissed(
        _ dismissed: Set<MeetingEvent.ID>,
        in events: [MeetingEvent],
        now: Date
    ) -> Set<MeetingEvent.ID> {
        guard !dismissed.isEmpty else { return [] }
        let liveIDs = Set(agenda(from: events, now: now).map(\.id))
        return dismissed.intersection(liveIDs)
    }

    /// Earliest undismissed event eligible for the menu bar right now.
    /// Before `dayStartMinutes`, only in-progress or imminent (<= 30 min) events appear.
    static func event(
        from events: [MeetingEvent],
        now: Date,
        dayStartMinutes: Int = defaultDayStartMinutes,
        dismissed: Set<MeetingEvent.ID> = [],
        calendar: Calendar = .current
    ) -> MeetingEvent? {
        let dayStart = dayStartDate(for: now, minutes: dayStartMinutes, calendar: calendar)
        let beforeDayStart = now < dayStart

        return agenda(from: events, now: now).first { event in
            guard !dismissed.contains(event.id) else { return false }
            if event.start <= now + nextDayGrace { return true }
            guard !beforeDayStart else { return false }
            return calendar.isDate(event.start, inSameDayAs: now)
        }
    }

    /// The earliest future moment when the menu bar label, agenda membership, live dismissals,
    /// or day-bounded fetch window can change.
    static func nextUpdateDate(
        from events: [MeetingEvent],
        now: Date,
        dayStartMinutes: Int = defaultDayStartMinutes,
        inProgressMode: InProgressMode = .remaining,
        dismissed: Set<MeetingEvent.ID> = [],
        calendar: Calendar = .current
    ) -> Date? {
        var candidates: [Date] = []

        let todayStart = calendar.startOfDay(for: now)
        if let rawNextDay = calendar.date(byAdding: .day, value: 1, to: todayStart) {
            let nextMidnight = calendar.startOfDay(for: rawNextDay)
            if nextMidnight > now {
                candidates.append(nextMidnight)
            }
        }

        let liveAgenda = agenda(from: events, now: now)
        let dayStart = dayStartDate(for: now, minutes: dayStartMinutes, calendar: calendar)

        if let current = event(
            from: liveAgenda, now: now, dayStartMinutes: dayStartMinutes, dismissed: dismissed,
            calendar: calendar)
        {
            if let transition = nextCountdownTransition(
                for: current, now: now, inProgressMode: inProgressMode)
            {
                candidates.append(transition)
            }
        } else if let upcoming = liveAgenda.first(where: { !dismissed.contains($0.id) }) {
            let graceStart = upcoming.start.addingTimeInterval(-nextDayGrace)
            if graceStart > now {
                candidates.append(graceStart)
            }
            if now < dayStart, calendar.isDate(upcoming.start, inSameDayAs: now) {
                candidates.append(dayStart)
            }
        }

        // Agenda membership, midnight-grace entry, and in-progress dots transition on event bounds.
        for item in liveAgenda {
            if item.start > now {
                candidates.append(item.start)
                if !calendar.isDate(item.start, inSameDayAs: now) {
                    let graceStart = item.start.addingTimeInterval(-nextDayGrace)
                    if graceStart > now {
                        candidates.append(graceStart)
                    }
                }
            }
            if item.end > now {
                candidates.append(item.end)
            }
        }

        return candidates.filter { $0 > now }.min()
    }

    /// DST-safe wall-clock time on `now`'s calendar day for `minutes` since midnight (`0...1439`).
    /// On a spring-forward day, a nonexistent time advances to the next valid wall-clock time;
    /// on a fall-back day, a repeated time resolves to its first occurrence.
    static func dayStartDate(for now: Date, minutes: Int, calendar: Calendar) -> Date {
        let clamped = max(0, min(maxDayStartMinutes, minutes))
        let (hour, minute) = clamped.quotientAndRemainder(dividingBy: 60)
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.date(from: components) ?? calendar.startOfDay(for: now)
    }

    /// Fixed non-DST reference date representing `minutes` since midnight, for binding a time picker.
    static func referenceTimeDate(minutes: Int, calendar: Calendar = .current) -> Date {
        let clamped = max(0, min(maxDayStartMinutes, minutes))
        let (hour, minute) = clamped.quotientAndRemainder(dividingBy: 60)
        var components = DateComponents(year: 2026, month: 1, day: 1, hour: hour, minute: minute)
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        return calendar.date(from: components)
            ?? dayStartDate(for: Date(), minutes: clamped, calendar: calendar)
    }

    static func minutesSinceMidnight(of date: Date, calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let total = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        return max(0, min(maxDayStartMinutes, total))
    }

    static func visibleTitle(for rawTitle: String, showTitles: Bool) -> String? {
        guard showTitles else { return nil }
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func title(_ title: String, cap: Int = titleCap) -> String {
        guard title.count > cap else { return title }
        return title.prefix(max(1, cap - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Menu bar display payload:
    /// - With a visible title: `Standup · 10a`, `Standup · 49m`, `Standup · Now`, `Standup · -25m` / `+25m`
    /// - Time-only (anchored with a calendar glyph): `at 10a`, `in 49m`, `Now`, `-25m` / `+25m`
    static func menuBarDisplay(
        for event: MeetingEvent,
        now: Date,
        showTitles: Bool,
        inProgressMode: InProgressMode = .remaining,
        calendar: Calendar = .current
    ) -> MenuBarDisplay {
        if let visible = visibleTitle(for: event.title, showTitles: showTitles) {
            let timing = countdown(
                for: event, now: now, inProgressMode: inProgressMode, includePreposition: false,
                calendar: calendar)
            return MenuBarDisplay(text: "\(title(visible)) · \(timing)", showsIcon: false)
        }
        let timing = countdown(
            for: event, now: now, inProgressMode: inProgressMode, includePreposition: true,
            calendar: calendar)
        return MenuBarDisplay(text: timing, showsIcon: true)
    }

    /// Compact timing string:
    /// - Upcoming > 59m: compact clock (`10a`, `10:30a`, `14:00`), prefixed with `at ` when anchored
    /// - Upcoming <= 59m: `59m`..`1m`, prefixed with `in ` when anchored
    /// - In progress (`.remaining`): `Now` for first 5 min, then `-25m` (or `-1.5h` when > 1 hr left)
    /// - In progress (`.elapsed`): `Now` for first minute, then `+1m`..`+59m` (or `+1h`, `+1.5h` >= 1 hr)
    static func countdown(
        for event: MeetingEvent,
        now: Date,
        inProgressMode: InProgressMode = .remaining,
        includePreposition: Bool = false,
        calendar: Calendar = .current
    ) -> String {
        if now < event.start {
            let delta = event.start.timeIntervalSince(now)
            if delta > minuteCountdownThreshold {
                let clockText = compactClock(event.start, calendar: calendar)
                return includePreposition ? "at \(clockText)" : clockText
            }
            let minutes = max(1, Int((delta / 60).rounded(.up)))
            return includePreposition ? "in \(minutes)m" : "\(minutes)m"
        }

        guard now < event.end else { return "Now" }

        switch inProgressMode {
        case .remaining:
            if now < event.start.addingTimeInterval(nowWindow) {
                return "Now"
            }
            return "-\(compactRemainingDuration(event.end.timeIntervalSince(now)))"
        case .elapsed:
            let elapsed = now.timeIntervalSince(event.start)
            if elapsed < elapsedNowWindow {
                return "Now"
            }
            return "+\(compactElapsedDuration(elapsed))"
        }
    }

    /// Compact clock time: `10a`, `10:30a`, `2p`, `12p` in 12-hour locales; `10:00`, `14:30` in 24-hour.
    static func compactClock(_ date: Date, calendar: Calendar = .current) -> String {
        let hour24 = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        if uses24HourClock(calendar: calendar) {
            return String(format: "%02d:%02d", hour24, minute)
        }
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        let period = hour24 < 12 ? "a" : "p"
        if minute == 0 {
            return "\(hour12)\(period)"
        }
        return String(format: "%d:%02d%@", hour12, minute, period)
    }

    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        date.formatted(calendar.formatStyle.hour().minute())
    }

    /// Compact range: `10:00–10:30 AM` when sharing AM/PM, `11:30 AM–12:30 PM` across noon.
    static func timeRange(
        start: Date, end: Date, calendar: Calendar = .current
    ) -> String {
        let startText = clock(start, calendar: calendar)
        if start == end { return startText }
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

    // MARK: - Private

    private static func uses24HourClock(calendar: Calendar) -> Bool {
        let locale = calendar.locale ?? Locale(identifier: "en_US")
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? ""
        return !format.contains("a")
    }

    private static func compactRemainingDuration(_ interval: TimeInterval) -> String {
        if interval <= 60 * 60 {
            let minutes = max(1, Int((interval / 60).rounded(.up)))
            return minutes == 60 ? "1h" : "\(minutes)m"
        }
        let halfHours = max(2, Int(ceil(interval / 1800 - 0.5)))
        return formatHalfHours(halfHours)
    }

    private static func compactElapsedDuration(_ elapsed: TimeInterval) -> String {
        if elapsed < 60 * 60 {
            let minutes = max(1, Int((elapsed / 60).rounded(.down)))
            return "\(minutes)m"
        }
        let halfHours = max(2, Int((elapsed / 1800 + 0.5).rounded(.down)))
        return formatHalfHours(halfHours)
    }

    private static func formatHalfHours(_ halfHours: Int) -> String {
        let (hours, half) = halfHours.quotientAndRemainder(dividingBy: 2)
        return half == 0 ? "\(hours)h" : "\(hours).5h"
    }

    private static func nextCountdownTransition(
        for event: MeetingEvent, now: Date, inProgressMode: InProgressMode
    ) -> Date? {
        if now < event.start {
            let delta = event.start.timeIntervalSince(now)
            if delta > minuteCountdownThreshold {
                return event.start.addingTimeInterval(-minuteCountdownThreshold)
            }
            let minutes = max(1, Int((delta / 60).rounded(.up)))
            return event.start.addingTimeInterval(-TimeInterval((minutes - 1) * 60))
        }

        guard now < event.end else { return nil }

        switch inProgressMode {
        case .remaining:
            let nowEnd = min(event.start.addingTimeInterval(nowWindow), event.end)
            if now < nowEnd {
                return nowEnd
            }
            let remaining = event.end.timeIntervalSince(now)
            if remaining > 60 * 60 {
                let halfHours = max(2, Int(ceil(remaining / 1800 - 0.5)))
                if halfHours > 2 {
                    return event.end.addingTimeInterval(-(Double(halfHours) - 0.5) * 1800)
                }
                return event.end.addingTimeInterval(-59 * 60)
            }
            let minutes = max(1, Int((remaining / 60).rounded(.up)))
            if minutes == 60 {
                return event.end.addingTimeInterval(-59 * 60)
            }
            return event.end.addingTimeInterval(-TimeInterval((minutes - 1) * 60))

        case .elapsed:
            let elapsed = now.timeIntervalSince(event.start)
            if elapsed < elapsedNowWindow {
                return min(event.start.addingTimeInterval(elapsedNowWindow), event.end)
            }
            if elapsed < 60 * 60 {
                let minutes = max(1, Int((elapsed / 60).rounded(.down)))
                return min(event.start.addingTimeInterval(TimeInterval((minutes + 1) * 60)), event.end)
            }
            let halfHours = max(2, Int((elapsed / 1800 + 0.5).rounded(.down)))
            return min(
                event.start.addingTimeInterval((Double(halfHours) + 0.5) * 1800), event.end)
        }
    }
}

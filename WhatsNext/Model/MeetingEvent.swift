import Foundation

struct MeetingEvent: Identifiable, Hashable, Sendable {
    /// Unique per occurrence: a recurring series shares one event identifier across every instance.
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let isDeclined: Bool
    let calendarColor: CalendarColor?
    /// EventKit's `calendarItemIdentifier` — the only handle Calendar.app's `ical://` URL accepts.
    let calendarItemID: String

    /// Published free/busy calendars send all-day events as timed midnight-to-midnight blocks with
    /// `isAllDay` unset, so length decides too. 23 hours is the shortest day, on spring-forward.
    var coversWholeDay: Bool { isAllDay || end.timeIntervalSince(start) >= 23 * 60 * 60 }

    func isInProgress(now: Date) -> Bool { start <= now && now < end }

    /// Incorporates `start` so recurring instances get distinct IDs and rescheduled occurrences
    /// get fresh identities.
    static func makeOccurrenceID(eventID: String, start: Date) -> ID {
        "\(eventID)|\(start.timeIntervalSinceReferenceDate)"
    }
}

extension MeetingEvent {
    struct CalendarColor: Hashable, Sendable {
        let red: Double
        let green: Double
        let blue: Double
    }
}

struct MeetingCalendar: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let accountName: String
    let color: MeetingEvent.CalendarColor?
}

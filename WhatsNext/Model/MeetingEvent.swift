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

    func isInProgress(now: Date) -> Bool { start <= now && now < end }

    /// Incorporates `start` so recurring instances are distinct and a rescheduled occurrence gets a
    /// fresh ID (intentionally reappearing in the menu bar if the earlier time was dismissed).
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

import AppKit
import EventKit

enum CalendarAccess: Sendable {
    case notDetermined
    case granted
    case denied
}

@MainActor
@Observable
final class CalendarStore {
    private(set) var events: [MeetingEvent] = []
    private(set) var calendars: [MeetingCalendar] = []
    private(set) var access: CalendarAccess = CalendarStore.currentAccess()

    @ObservationIgnored var onWake: (@MainActor () -> Void)?

    private let defaults = UserDefaults.standard
    private let hiddenKey = "hiddenMeetingCalendars"
    private var hiddenCalendarIDs: Set<String>

    @ObservationIgnored private var eventStore: EKEventStore?
    @ObservationIgnored private var changeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var wakeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var lastReloadAt: Date?

    private static let staleAfter: TimeInterval = 10 * 60
    private static let fetchDays = 2

    init() {
        hiddenCalendarIDs = Set(defaults.stringArray(forKey: hiddenKey) ?? [])
    }

    var enabledCalendarCount: Int {
        calendars.filter { !hiddenCalendarIDs.contains($0.id) }.count
    }

    // MARK: - Access

    static func currentAccess() -> CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    nonisolated private static func requestFullAccess() async -> Bool {
        (try? await EKEventStore().requestFullAccessToEvents()) ?? false
    }

    static func openCalendarSettings() {
        guard
            let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        else { return }
        NSWorkspace.shared.open(url)
    }

    func refreshAccess() {
        let current = Self.currentAccess()
        guard current != access else { return }
        access = current
        if current == .granted {
            // A store built before the grant never sees the new calendars; rebuild it.
            resetEventStore()
            reload()
        } else {
            events = []
            calendars = []
        }
    }

    func requestAccess() async -> Bool {
        let granted = await Self.requestFullAccess()
        access = Self.currentAccess()
        guard granted else { return false }
        resetEventStore()
        reload()
        return true
    }

    // MARK: - Lifecycle

    func start() {
        observeWake()
        access = Self.currentAccess()
        guard access == .granted else { return }
        Task { reload() }
    }

    func reloadIfStale(now: Date) {
        if Self.currentAccess() != access {
            refreshAccess()
            return
        }
        guard access == .granted else { return }
        guard let lastReloadAt else {
            reload()
            return
        }
        let aged = now.timeIntervalSince(lastReloadAt) >= Self.staleAfter
        let rolled = !Calendar.current.isDate(lastReloadAt, inSameDayAs: now)
        guard aged || rolled else { return }
        reload()
    }

    func reload() {
        lastReloadAt = Date()
        access = Self.currentAccess()
        guard access == .granted else {
            events = []
            calendars = []
            return
        }

        let store = eventStore ?? EKEventStore()
        eventStore = store
        observeStoreChanges(store)

        let sources = store.calendars(for: .event)
        calendars =
            sources
            .map {
                MeetingCalendar(
                    id: $0.calendarIdentifier,
                    title: $0.title,
                    accountName: $0.source.title,
                    color: Self.color(of: $0))
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

        let selected = sources.filter { !hiddenCalendarIDs.contains($0.calendarIdentifier) }
        let now = Date()
        let startOfToday = Calendar.current.startOfDay(for: now)
        guard !selected.isEmpty,
            let endBase = Calendar.current.date(byAdding: .day, value: Self.fetchDays, to: startOfToday)
        else {
            events = []
            return
        }
        let end = endBase.addingTimeInterval(MenuBarSummary.nextDayGrace)
        let predicate = store.predicateForEvents(withStart: startOfToday, end: end, calendars: selected)
        let next = store.events(matching: predicate).compactMap(Self.meeting(from:))
        if next != events {
            events = next
        }
    }

    // MARK: - Per-calendar toggles

    func isEnabled(_ calendar: MeetingCalendar) -> Bool {
        !hiddenCalendarIDs.contains(calendar.id)
    }

    func setEnabled(_ enabled: Bool, for calendar: MeetingCalendar) {
        if enabled {
            hiddenCalendarIDs.remove(calendar.id)
        } else {
            hiddenCalendarIDs.insert(calendar.id)
        }
        defaults.set(Array(hiddenCalendarIDs), forKey: hiddenKey)
        reload()
    }

    // MARK: - Private

    private func resetEventStore() {
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
            self.changeObserver = nil
        }
        eventStore = nil
    }

    private func observeStoreChanges(_ store: EKEventStore) {
        guard changeObserver == nil else { return }
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
    }

    private func observeWake() {
        guard wakeObserver == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.onWake?()
                self?.reload()
            }
        }
    }

    private static func meeting(from event: EKEvent) -> MeetingEvent? {
        guard event.status != .canceled,
            event.availability != .free,
            let start = event.startDate,
            let end = event.endDate,
            let calendar = event.calendar
        else { return nil }
        let me = event.attendees?.first { $0.isCurrentUser }
        return MeetingEvent(
            id: occurrenceID(of: event, start: start),
            title: event.title ?? "",
            start: start,
            end: end,
            isAllDay: event.isAllDay,
            isDeclined: me?.participantStatus == .declined,
            calendarColor: color(of: calendar),
            calendarItemID: event.calendarItemIdentifier)
    }

    private static func occurrenceID(of event: EKEvent, start: Date) -> MeetingEvent.ID {
        (event.eventIdentifier ?? event.calendarItemIdentifier)
            + "|\(start.timeIntervalSinceReferenceDate)"
    }

    private static func color(of calendar: EKCalendar) -> MeetingEvent.CalendarColor? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let components = calendar.cgColor?.converted(
                to: space, intent: .defaultIntent, options: nil)?.components,
            components.count >= 3
        else { return nil }
        return MeetingEvent.CalendarColor(
            red: components[0], green: components[1], blue: components[2])
    }
}

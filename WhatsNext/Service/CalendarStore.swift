import AppKit
import EventKit
import os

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

    @ObservationIgnored var onEventsChanged: (@MainActor () -> Void)?
    @ObservationIgnored var onAccessChanged: (@MainActor (CalendarAccess) -> Void)?

    private let defaults = UserDefaults.standard
    private let hiddenKey = "hiddenMeetingCalendars"
    private var hiddenCalendarIDs: Set<String>

    @ObservationIgnored private var eventStore: EKEventStore?
    @ObservationIgnored private var changeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private let debounceLock = OSAllocatedUnfairLock<Task<Void, Never>?>(
        initialState: nil)
    @ObservationIgnored private var fetchedDayStart: Date?
    @ObservationIgnored private var fetchedTimeZone: TimeZone?

    /// Coalesces rapid `.EKEventStoreChanged` bursts during CalDAV/ICS syncs into one reload.
    private static let changeDebounce: Duration = .milliseconds(300)

    init() {
        hiddenCalendarIDs = Set(defaults.stringArray(forKey: hiddenKey) ?? [])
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
            resetEventStore()
            clearSnapshot()
        }
        onAccessChanged?(current)
    }

    func requestAccess() async -> Bool {
        let granted = await Self.requestFullAccess()
        let current = Self.currentAccess()
        let changed = current != access
        access = current
        if granted && current == .granted {
            resetEventStore()
            reload()
        } else if current != .granted {
            resetEventStore()
            clearSnapshot()
        }
        if changed {
            onAccessChanged?(current)
        }
        return granted && current == .granted
    }

    // MARK: - Lifecycle

    func start() {
        access = Self.currentAccess()
        guard access == .granted else { return }
        // Deferred so EventKit XPC warm-up does not block launch.
        Task { [weak self] in self?.reload() }
    }

    func stop() {
        cancelDebouncedReload()
        resetEventStore()
    }

    /// Reloads only when the calendar day or system time zone changed since the last fetch.
    func reloadIfDayOrZoneChanged(now: Date = Date()) {
        guard access == .granted else { return }
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        let currentZone = calendar.timeZone
        guard fetchedDayStart != todayStart || fetchedTimeZone != currentZone else { return }
        reload(now: now)
    }

    /// Asks EventKit to pull updates from remote calendar sources (CalDAV, iCloud, Exchange,
    /// subscribed feeds) when macOS deems a sync necessary, and refreshes the local snapshot.
    /// Remote updates arrive asynchronously via `.EKEventStoreChanged`.
    func refreshSources(now: Date = Date()) {
        refreshAccess()
        guard access == .granted else { return }
        let store = eventStore ?? EKEventStore()
        eventStore = store
        observeStoreChanges(store)
        store.refreshSourcesIfNecessary()
        reload(now: now)
    }

    func reload(now: Date = Date()) {
        cancelDebouncedReload()

        let current = Self.currentAccess()
        if current != access {
            access = current
            if current != .granted {
                resetEventStore()
                clearSnapshot()
            }
            onAccessChanged?(current)
        }
        guard access == .granted else {
            clearSnapshot()
            return
        }

        let store = eventStore ?? EKEventStore()
        eventStore = store
        observeStoreChanges(store)

        let sources = store.calendars(for: .event)
        var colorsByCalendarID: [String: MeetingEvent.CalendarColor] = [:]
        colorsByCalendarID.reserveCapacity(sources.count)

        let nextCalendars =
            sources
            .map { source in
                let color = Self.color(of: source)
                if let color {
                    colorsByCalendarID[source.calendarIdentifier] = color
                }
                return MeetingCalendar(
                    id: source.calendarIdentifier,
                    title: source.title,
                    accountName: source.source.title,
                    color: color)
            }
            .sorted {
                let order = $0.title.localizedCaseInsensitiveCompare($1.title)
                return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
            }
        if nextCalendars != calendars {
            calendars = nextCalendars
        }

        let calendar = Calendar.current
        fetchedDayStart = calendar.startOfDay(for: now)
        fetchedTimeZone = calendar.timeZone

        let selected = sources.filter { !hiddenCalendarIDs.contains($0.calendarIdentifier) }
        guard !selected.isEmpty,
            let interval = MenuBarSummary.fetchInterval(from: now, calendar: calendar)
        else {
            publish([])
            return
        }

        let predicate = store.predicateForEvents(
            withStart: interval.start, end: interval.end, calendars: selected)
        let next = MenuBarSummary.sorted(
            store.events(matching: predicate).compactMap {
                Self.meeting(from: $0, colorsByCalendarID: colorsByCalendarID)
            })
        publish(next)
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

    private func publish(_ next: [MeetingEvent]) {
        guard next != events else { return }
        events = next
        onEventsChanged?()
    }

    private func clearSnapshot() {
        fetchedDayStart = nil
        fetchedTimeZone = nil
        if !calendars.isEmpty { calendars = [] }
        publish([])
    }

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
            Task { @MainActor in self?.scheduleDebouncedReload() }
        }
    }

    private func scheduleDebouncedReload() {
        cancelDebouncedReload()
        let task = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.changeDebounce)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.debounceLock.withLock { $0 = nil }
            self.reload()
        }
        debounceLock.withLock { $0 = task }
    }

    private func cancelDebouncedReload() {
        debounceLock.withLock {
            $0?.cancel()
            $0 = nil
        }
    }

    deinit {
        debounceLock.withLock {
            $0?.cancel()
            $0 = nil
        }
    }

    private static func meeting(
        from event: EKEvent,
        colorsByCalendarID: [String: MeetingEvent.CalendarColor]
    ) -> MeetingEvent? {
        guard event.status != .canceled,
            event.availability != .free,
            let start = event.startDate,
            let end = event.endDate,
            end > start,
            let calendar = event.calendar
        else { return nil }
        let me = event.attendees?.first { $0.isCurrentUser }
        return MeetingEvent(
            id: MeetingEvent.makeOccurrenceID(
                eventID: event.eventIdentifier ?? event.calendarItemIdentifier, start: start),
            title: event.title ?? "",
            start: start,
            end: end,
            isAllDay: event.isAllDay,
            isDeclined: me?.participantStatus == .declined,
            calendarColor: colorsByCalendarID[calendar.calendarIdentifier],
            calendarItemID: event.calendarItemIdentifier)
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

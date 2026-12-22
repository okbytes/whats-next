import AppKit

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    let store = CalendarStore()
    let clock = MeetingClock()
    @ObservationIgnored let settingsWindow = SettingsWindowController()

    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Key: String {
        case eventTitleMode
        case dayStartHour
    }

    var eventTitleMode: EventTitleMode {
        didSet { defaults.set(eventTitleMode.rawValue, forKey: Key.eventTitleMode.rawValue) }
    }

    var dayStartHour: Int {
        didSet { defaults.set(dayStartHour, forKey: Key.dayStartHour.rawValue) }
    }

    private(set) var dismissed: Set<MeetingEvent.ID> = []

    private init() {
        eventTitleMode =
            EventTitleMode(rawValue: defaults.integer(forKey: Key.eventTitleMode.rawValue))
            ?? .hideBusy
        dayStartHour =
            (defaults.object(forKey: Key.dayStartHour.rawValue) as? Int)
            .map { max(0, min(MenuBarSummary.maxDayStartHour, $0)) } ?? 6
    }

    var menuBarEvent: MeetingEvent? {
        guard store.access == .granted else { return nil }
        return MenuBarSummary.event(
            from: store.events,
            now: clock.now,
            dayStartHour: dayStartHour,
            dismissed: dismissed)
    }

    var menuBarAgenda: [MeetingDayGroup] {
        let now = clock.now
        return MeetingDayGroup.grouping(
            MenuBarSummary.agenda(from: store.events, now: now), now: now, calendar: .current)
    }

    var hasDismissedEvents: Bool {
        !dismissed.isEmpty
    }

    func start() {
        store.onWake = { [weak self] in
            self?.clock.refresh()
        }
        clock.onTick = { [weak self] in
            guard let self else { return }
            self.store.reloadIfStale(now: self.clock.now)
            self.pruneDismissals()
        }
        store.start()
        clock.start()
    }

    func requestAccess() {
        store.refreshAccess()
        if store.access == .denied {
            CalendarStore.openCalendarSettings()
            return
        }
        NSApp.activate()
        Task { _ = await store.requestAccess() }
    }

    func dismiss(_ meeting: MeetingEvent) {
        dismissed.insert(meeting.id)
    }

    func restoreDismissed() {
        dismissed.removeAll()
    }

    func openInCalendar(_ meeting: MeetingEvent) {
        let encoded =
            meeting.calendarItemID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
            ?? meeting.calendarItemID
        guard
            let url = URL(string: "ical://ekevent/\(encoded)?method=show&options=more")
        else { return }
        NSWorkspace.shared.open(url)
    }

    func showSettings() {
        settingsWindow.show()
    }

    private func pruneDismissals() {
        guard !dismissed.isEmpty else { return }
        let live = dismissed.intersection(store.events.map(\.id))
        if live != dismissed {
            dismissed = live
        }
    }
}

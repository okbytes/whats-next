import AppKit
import os

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    let store = CalendarStore()
    let clock = MeetingClock()
    @ObservationIgnored let settingsWindow = SettingsWindowController()

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.okbytes.whats-next",
        category: "AppModel")
    @ObservationIgnored private var started = false
    @ObservationIgnored private var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    private enum Key: String {
        case showTitles
        case dayStartMinutes
        case inProgressMode
        // Legacy keys from earlier draft for clean migration.
        case legacyEventTitleMode = "eventTitleMode"
        case legacyDayStartHour = "dayStartHour"
    }

    var showTitles: Bool {
        didSet { defaults.set(showTitles, forKey: Key.showTitles.rawValue) }
    }

    var dayStartMinutes: Int {
        didSet {
            defaults.set(dayStartMinutes, forKey: Key.dayStartMinutes.rawValue)
            syncMenuBarVisibility()
            clock.reschedule()
        }
    }

    var inProgressMode: InProgressMode {
        didSet {
            defaults.set(inProgressMode.rawValue, forKey: Key.inProgressMode.rawValue)
            clock.reschedule()
        }
    }

    private(set) var dismissed: Set<MeetingEvent.ID> = []

    /// Stored and updated only on flips so the `MenuBarExtra` scene never re-evaluates on ticks.
    private(set) var showsMenuBarItem = true

    private init() {
        if let saved = defaults.object(forKey: Key.showTitles.rawValue) as? Bool {
            showTitles = saved
        } else if let legacyMode = defaults.object(forKey: Key.legacyEventTitleMode.rawValue) as? Int {
            showTitles = legacyMode != 1
        } else {
            showTitles = true
        }

        if let savedMinutes = defaults.object(forKey: Key.dayStartMinutes.rawValue) as? Int {
            dayStartMinutes = max(0, min(MenuBarSummary.maxDayStartMinutes, savedMinutes))
        } else if let legacyHour = defaults.object(forKey: Key.legacyDayStartHour.rawValue) as? Int {
            dayStartMinutes = max(0, min(MenuBarSummary.maxDayStartMinutes, legacyHour * 60))
        } else {
            dayStartMinutes = MenuBarSummary.defaultDayStartMinutes
        }

        inProgressMode =
            (defaults.object(forKey: Key.inProgressMode.rawValue) as? Int)
            .flatMap(InProgressMode.init(rawValue:)) ?? .remaining
    }

    var menuBarEvent: MeetingEvent? {
        guard store.access == .granted else { return nil }
        return MenuBarSummary.event(
            from: store.events,
            now: clock.now,
            dayStartMinutes: dayStartMinutes,
            dismissed: dismissed)
    }

    var menuBarAgenda: [MeetingDayGroup] {
        let now = clock.now
        return MeetingDayGroup.grouping(
            MenuBarSummary.upcomingAgenda(from: store.events, now: now, calendar: .current),
            now: now,
            calendar: .current)
    }

    var hasDismissedEvents: Bool {
        !MenuBarSummary.liveDismissed(dismissed, in: store.events, now: clock.now).isEmpty
    }

    func start() {
        guard !started else { return }
        started = true

        store.onEventsChanged = { [weak self] in
            guard let self else { return }
            let now = Date()
            self.pruneDismissals(at: now)
            self.clock.refreshAndSchedule(now: now)
            self.syncMenuBarVisibility()
        }
        store.onAccessChanged = { [weak self] access in
            guard let self else { return }
            if access == .granted {
                self.clock.refreshAndSchedule()
            } else {
                self.dismissed.removeAll()
                self.clock.stop()
            }
            self.syncMenuBarVisibility()
        }
        clock.configure(
            nextWake: { [weak self] now in
                guard let self, self.store.access == .granted else { return nil }
                return MenuBarSummary.nextUpdateDate(
                    from: self.store.events,
                    now: now,
                    dayStartMinutes: self.dayStartMinutes,
                    inProgressMode: self.inProgressMode,
                    dismissed: self.dismissed,
                    calendar: .current)
            },
            onWake: { [weak self] now in
                guard let self else { return }
                self.store.reloadIfDayOrZoneChanged(now: now)
                self.pruneDismissals(at: now)
                self.syncMenuBarVisibility()
            })

        observeEnvironmentChanges()
        store.start()
        if store.access == .granted {
            clock.refreshAndSchedule()
        }
        syncMenuBarVisibility()
    }

    func stop() {
        for (center, token) in observers {
            center.removeObserver(token)
        }
        observers.removeAll()
        clock.stop()
        store.stop()
        started = false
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
        syncMenuBarVisibility()
        clock.reschedule()
    }

    func restoreDismissed() {
        dismissed.removeAll()
        syncMenuBarVisibility()
        clock.reschedule()
    }

    func openInCalendar(_ meeting: MeetingEvent) {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        let encoded =
            meeting.calendarItemID.addingPercentEncoding(withAllowedCharacters: allowed)
            ?? meeting.calendarItemID
        guard
            let url = URL(string: "ical://ekevent/\(encoded)?method=show&options=more")
        else { return }
        if !NSWorkspace.shared.open(url) {
            logger.warning("Failed to open event in Calendar.app via ical:// URL")
        }
    }

    func showSettings() {
        settingsWindow.show()
    }

    // MARK: - Private

    private func syncMenuBarVisibility() {
        let visible = store.access != .granted || menuBarEvent != nil
        if visible != showsMenuBarItem {
            showsMenuBarItem = visible
        }
    }

    private func observeEnvironmentChanges() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        observe(workspaceCenter, name: NSWorkspace.didWakeNotification) { [weak self] in
            self?.handleTimeEnvironmentChange()
        }

        let center = NotificationCenter.default
        observe(center, name: .NSSystemTimeZoneDidChange) { [weak self] in
            self?.handleTimeEnvironmentChange()
        }
        observe(center, name: .NSSystemClockDidChange) { [weak self] in
            self?.handleTimeEnvironmentChange()
        }
        observe(center, name: .NSCalendarDayChanged) { [weak self] in
            self?.handleTimeEnvironmentChange()
        }
        observe(center, name: NSApplication.didBecomeActiveNotification) { [weak self] in
            self?.handleAppActivated()
        }
        observe(center, name: NSMenu.didBeginTrackingNotification) { [weak self] in
            self?.handleMenuOpen()
        }
    }

    private func observe(
        _ center: NotificationCenter,
        name: Notification.Name,
        handler: @escaping @MainActor () -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            Task { @MainActor in handler() }
        }
        observers.append((center, token))
    }

    private func handleTimeEnvironmentChange() {
        let now = Date()
        let wasGranted = store.access == .granted
        store.refreshAccess()
        if store.access == .granted {
            if wasGranted {
                store.reload(now: now)
            }
            pruneDismissals(at: now)
            clock.refreshAndSchedule(now: now)
        }
        syncMenuBarVisibility()
    }

    private func handleAppActivated() {
        store.refreshAccess()
        if store.access == .granted {
            let now = Date()
            store.reloadIfDayOrZoneChanged(now: now)
            pruneDismissals(at: now)
            clock.refreshAndSchedule(now: now)
        }
        syncMenuBarVisibility()
    }

    private func handleMenuOpen() {
        store.refreshAccess()
        guard store.access == .granted else { return }
        let now = Date()
        store.reloadIfDayOrZoneChanged(now: now)
        pruneDismissals(at: now)
        if abs(now.timeIntervalSince(clock.now)) >= 1 {
            clock.refreshAndSchedule(now: now)
        }
        syncMenuBarVisibility()
    }

    private func pruneDismissals(at now: Date) {
        guard !dismissed.isEmpty else { return }
        let live = MenuBarSummary.liveDismissed(dismissed, in: store.events, now: now)
        if live != dismissed {
            dismissed = live
        }
    }
}

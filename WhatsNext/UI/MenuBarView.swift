import AppKit
import SwiftUI

struct CalendarMenuBarLabel: View {
    private var model: AppModel { AppModel.shared }

    var body: some View {
        if let meeting = model.menuBarEvent {
            let display = MenuBarSummary.menuBarDisplay(
                for: meeting,
                now: model.clock.now,
                showTitles: model.showTitles)
            if let badge = display.badge, let label = timeLabel(display.text, badge: badge) {
                Image(nsImage: label)
                    .accessibilityLabel("What's Next: \(display.text)")
            } else {
                Text(display.text)
                    .monospacedDigit()
                    .accessibilityLabel("What's Next: \(display.text)")
            }
        } else {
            Image(systemName: "calendar")
                .accessibilityLabel("What's Next: calendar access needed")
        }
    }

    // MenuBarExtra applies its own sizing to separate image and text labels.
    // Render them together so the badge stays aligned with the digits.
    private func timeLabel(_ text: String, badge: MenuBarDisplay.Badge) -> NSImage? {
        let symbol = switch badge {
        case .at: "at"
        case .upcoming: "hourglass"
        case .playing: "play.circle"
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        let renderer = ImageRenderer(content:
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 14, height: 14)
                Text(verbatim: text)
                    .font(Font(font))
            }
            .fixedSize()
            .foregroundStyle(.black)
        )
        renderer.scale = 2
        let image = renderer.nsImage
        // The status item ignores SwiftUI's `.renderingMode(.template)` and would draw this black.
        image?.isTemplate = true
        return image
    }
}

struct CalendarMenuBarMenu: View {
    var body: some View {
        Group {
            let model = AppModel.shared
            let access = model.store.access

            if access == .notDetermined {
                Section {
                    Button("Allow Calendar Access…", systemImage: "calendar.badge.plus") {
                        model.requestAccess()
                    }
                }
            } else if access == .denied {
                Section {
                    Button("Open Calendar Settings…", systemImage: "lock.shield") {
                        CalendarStore.openCalendarSettings()
                    }
                }
            } else {
                MenuBarAgenda()
            }

            Section {
                if access == .granted {
                    Button("Reload Calendars") {
                        model.reloadCalendars()
                    }
                }

                Button("Settings…") {
                    model.showSettings()
                }
                .keyboardShortcut(",")

                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q")
            }
        }
        .labelStyle(.titleAndIcon)
    }
}

private struct MenuBarAgenda: View {
    var body: some View {
        let model = AppModel.shared
        let now = model.clock.now
        let groups = model.menuBarAgenda
        let current = groups.flatMap(\.meetings).filter { $0.isInProgress(now: now) }

        if groups.isEmpty {
            Section {
                Text("No upcoming events")
            }
        }
        if !current.isEmpty {
            Section("Now") {
                ForEach(current) { MeetingItem(meeting: $0) }
            }
        }
        ForEach(groups) { group in
            let upcoming = group.meetings.filter { !$0.isInProgress(now: now) }
            if !upcoming.isEmpty {
                Section(group.day.title(calendar: .current)) {
                    ForEach(upcoming) { MeetingItem(meeting: $0) }
                }
            }
        }
    }
}

private struct MeetingItem: View {
    let meeting: MeetingEvent

    var body: some View {
        let model = AppModel.shared
        let time = MenuBarSummary.timeRange(start: meeting.start, end: meeting.end)
        let title = MenuBarSummary.visibleTitle(for: meeting.title, showTitles: model.showTitles)

        Button {
            model.openInCalendar(meeting)
        } label: {
            Label {
                Text(title ?? time)
            } icon: {
                CalendarSymbol(name: "circle.fill", color: meeting.calendarColor)
            }
            // A sibling `Text` becomes the native menu item subtitle.
            if title != nil {
                Text(time)
            }
        }
    }
}

private struct CalendarSymbol: View {
    let name: String
    let color: MeetingEvent.CalendarColor?

    var body: some View {
        if let image = color?.menuSymbol(name) {
            Image(nsImage: image)
        } else {
            Image(systemName: name)
        }
    }
}

extension MeetingEvent.CalendarColor {
    fileprivate var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    fileprivate func menuSymbol(_ name: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(
            pointSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular
        ).applying(NSImage.SymbolConfiguration(paletteColors: [nsColor]))
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = false
        return image
    }
}

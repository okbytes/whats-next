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
                    .renderingMode(.template)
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
        return renderer.nsImage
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
                let currentEvent = model.menuBarEvent
                let hasDismissed = model.hasDismissedEvents
                if currentEvent != nil || hasDismissed {
                    Section {
                        if let meeting = currentEvent {
                            Button(
                                "Dismiss \(MenuBarSummary.clock(meeting.start))",
                                systemImage: "xmark.circle"
                            ) {
                                model.dismiss(meeting)
                            }
                        }
                        if hasDismissed {
                            Button("Restore Dismissed", systemImage: "arrow.uturn.backward") {
                                model.restoreDismissed()
                            }
                        }
                    }
                }
                MenuBarAgenda()
            }

            Section {
                Button("Settings…", systemImage: "gearshape") {
                    model.showSettings()
                }
                .keyboardShortcut(",")

                Button("Quit", systemImage: "power") {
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
        let showTitles = model.showTitles
        let groups = model.menuBarAgenda

        if groups.isEmpty {
            Section {
                Text("No upcoming events")
            }
        } else {
            ForEach(groups) { group in
                Section(group.day.title(calendar: .current)) {
                    ForEach(group.meetings) { meeting in
                        Button {
                            model.openInCalendar(meeting)
                        } label: {
                            Label {
                                Text(Self.rowText(for: meeting, showTitles: showTitles))
                                    .monospacedDigit()
                            } icon: {
                                CalendarSymbol(
                                    name: meeting.isInProgress(now: now) ? "circle.fill" : "circle",
                                    color: meeting.calendarColor)
                            }
                        }
                    }
                }
            }
        }
    }

    private static func rowText(for meeting: MeetingEvent, showTitles: Bool) -> String {
        let range = MenuBarSummary.timeRange(start: meeting.start, end: meeting.end)
        guard let title = MenuBarSummary.visibleTitle(for: meeting.title, showTitles: showTitles)
        else {
            return range
        }
        return "\(range)  \(title)"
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

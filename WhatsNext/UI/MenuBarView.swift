import AppKit
import SwiftUI

struct CalendarMenuBarLabel: View {
    private var model: AppModel { AppModel.shared }

    var body: some View {
        if let meeting = model.menuBarEvent {
            HStack(spacing: 4) {
                if model.store.enabledCalendarCount > 1, let color = meeting.calendarColor {
                    Image(nsImage: color.menuBarDot).accessibilityHidden(true)
                }
                let text = MenuBarSummary.label(
                    for: meeting,
                    now: model.clock.now,
                    titleMode: model.eventTitleMode)
                Text(text)
                    .monospacedDigit()
                    .accessibilityLabel("What's Next: \(text)")
            }
        } else {
            Image(systemName: "calendar")
                .accessibilityLabel("What's Next: no upcoming event")
        }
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
                if model.menuBarEvent != nil || model.hasDismissedEvents {
                    Section {
                        if let meeting = model.menuBarEvent {
                            Button(
                                "Dismiss \(MenuBarSummary.clock(meeting.start))",
                                systemImage: "xmark.circle"
                            ) {
                                model.dismiss(meeting)
                            }
                        }
                        if model.hasDismissedEvents {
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

                Button("Quit What's Next", systemImage: "power") {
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
        let titleMode = model.eventTitleMode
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
                                Text(Self.rowText(for: meeting, titleMode: titleMode))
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

    private static func rowText(for meeting: MeetingEvent, titleMode: EventTitleMode) -> String {
        let range = MenuBarSummary.timeRange(start: meeting.start, end: meeting.end)
        guard let title = titleMode.visibleTitle(for: meeting.title) else {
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

    fileprivate var menuBarDot: NSImage {
        let size = NSSize(width: 7, height: 7)
        let image = NSImage(size: size, flipped: false) { rect in
            nsColor.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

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

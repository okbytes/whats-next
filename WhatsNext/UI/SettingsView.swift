import SwiftUI

struct SettingsView: View {
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    private var model: AppModel { AppModel.shared }
    private var store: CalendarStore { model.store }

    var body: some View {
        @Bindable var model = model
        Form {
            if store.access == .notDetermined {
                Section {
                    LabeledContent {
                        Button("Allow Calendar Access…") {
                            model.requestAccess()
                        }
                    } label: {
                        Text("Calendar access is needed")
                        Text("Reads today's and tomorrow's events locally. Nothing leaves this Mac.")
                    }
                }
            } else if store.access == .denied {
                Section {
                    LabeledContent {
                        Button("Open System Settings…") {
                            CalendarStore.openCalendarSettings()
                        }
                    } label: {
                        Text("Calendar access is off")
                        Text("Allow access in Privacy & Security ▸ Calendars.")
                    }
                }
            }

            Section("Menu Bar") {
                Picker(selection: $model.eventTitleMode) {
                    ForEach(EventTitleMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    Text("Event Titles")
                    Text(model.eventTitleMode.subtitle)
                }

                Picker(selection: $model.dayStartHour) {
                    ForEach(0...MenuBarSummary.maxDayStartHour, id: \.self) { hour in
                        Text(Self.hourLabel(hour)).tag(hour)
                    }
                } label: {
                    Text("Day Starts At")
                    Text("Stay quiet overnight until this hour.")
                }
            }

            Section("Calendars") {
                if store.calendars.isEmpty {
                    Text(
                        store.access == .granted
                            ? "No calendars on this Mac."
                            : "Grant calendar access above to pick calendars."
                    )
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    ForEach(store.calendars) { calendar in
                        CalendarRow(calendar: calendar)
                    }
                }
            }

            Section("General") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        LaunchAtLogin.set(enabled)
                    }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 420)
        .onAppear {
            store.refreshAccess()
            launchAtLogin = LaunchAtLogin.isEnabled
        }
    }

    private static func hourLabel(_ hour: Int) -> String {
        let date = MenuBarSummary.dayStartDate(for: Date(), hour: hour, calendar: .current)
        let formatted = MenuBarSummary.clock(date, calendar: .current)
        return hour == 0 ? "\(formatted) (Midnight)" : formatted
    }
}

private struct CalendarRow: View {
    let calendar: MeetingCalendar

    private var store: CalendarStore { AppModel.shared.store }

    var body: some View {
        LabeledContent {
            Toggle("", isOn: binding)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .accessibilityLabel("Include \(calendar.title)")
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(calendar.title)
                    if !calendar.accountName.isEmpty {
                        Text(calendar.accountName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var dotColor: Color {
        guard let color = calendar.color else { return .secondary }
        return Color(.sRGB, red: color.red, green: color.green, blue: color.blue)
    }

    private var binding: Binding<Bool> {
        Binding(
            get: { store.isEnabled(calendar) },
            set: { store.setEnabled($0, for: calendar) }
        )
    }
}

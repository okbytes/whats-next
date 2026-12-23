import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var onNaturalHeightChange: ((CGFloat) -> Void)? = nil

    @State private var launchStatus = LaunchAtLogin.status
    @State private var launchError: String?
    @State private var rootHeight: CGFloat = 0
    @State private var calendarsViewportHeight: CGFloat = 0
    @State private var calendarsContentHeight: CGFloat = 0

    private var model: AppModel { AppModel.shared }
    private var store: CalendarStore { model.store }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            if store.access == .notDetermined {
                SettingsCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Calendar access is needed")
                            Text("Reads today's events locally. Nothing leaves this Mac.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Allow Calendar Access…") {
                            model.requestAccess()
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            } else if store.access == .denied {
                SettingsCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Calendar access is off")
                            Text("Allow access in Privacy & Security ▸ Calendars.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open System Settings…") {
                            CalendarStore.openCalendarSettings()
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }

            SettingsSection(title: "Menu Bar") {
                SettingsCard {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Show titles")
                            Spacer()
                            Toggle("Show titles", isOn: $model.showTitles)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)

                        Divider().padding(.horizontal, 12)

                        HStack {
                            Text("Day starts at")
                            Spacer()
                            DatePicker(
                                "Day starts at",
                                selection: dayStartBinding,
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            .datePickerStyle(.stepperField)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)

                        Divider().padding(.horizontal, 12)

                        HStack {
                            Text("Count up in progress")
                            Spacer()
                            Toggle("Count up in progress", isOn: countUpBinding)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)

                        if model.hasDismissedEvents {
                            Divider().padding(.horizontal, 12)
                            HStack {
                                Text("Dismissed events")
                                Spacer()
                                Button("Restore Dismissed") {
                                    model.restoreDismissed()
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                    }
                }
            }

            SettingsSection(
                title: "Calendars",
                footer: store.calendars.isEmpty ? nil : "New calendars are included automatically."
            ) {
                SettingsCard {
                    if store.calendars.isEmpty {
                        Text(
                            store.access == .granted
                                ? "No calendars on this Mac."
                                : "Grant calendar access above to pick calendars."
                        )
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 72, alignment: .center)
                        .padding(.horizontal, 12)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                            calendarsViewportHeight = h
                            calendarsContentHeight = h
                            reportNaturalHeight()
                        }
                    } else {
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(Array(store.calendars.enumerated()), id: \.element.id) {
                                    index, calendar in
                                    if index > 0 {
                                        Divider().padding(.horizontal, 12)
                                    }
                                    CalendarRow(calendar: calendar)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                }
                            }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                                calendarsContentHeight = h
                                reportNaturalHeight()
                            }
                        }
                        .frame(
                            minHeight: min(88, max(calendarsContentHeight, 44)),
                            maxHeight: calendarsContentHeight > 0 ? calendarsContentHeight : .infinity
                        )
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
                            calendarsViewportHeight = h
                            reportNaturalHeight()
                        }
                    }
                }
            }

            SettingsSection(title: "General", footer: Self.versionLabel) {
                SettingsCard {
                    VStack(spacing: 0) {
                        HStack {
                            Text("Launch at login")
                            Spacer()
                            Toggle("Launch at login", isOn: launchAtLoginBinding)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)

                        if launchStatus == .requiresApproval {
                            Divider().padding(.horizontal, 12)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Approval needed")
                                    Text("Allow What's Next in System Settings ▸ General ▸ Login Items.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Cancel") {
                                    do {
                                        launchStatus = try LaunchAtLogin.set(false)
                                        launchError = nil
                                    } catch {
                                        launchStatus = LaunchAtLogin.status
                                        launchError = error.localizedDescription
                                    }
                                }
                                Button("Open Login Items…") {
                                    LaunchAtLogin.openLoginItemsSettings()
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                        } else if let launchError {
                            Divider().padding(.horizontal, 12)
                            Text(launchError)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in
            rootHeight = h
            reportNaturalHeight()
        }
        .onAppear {
            refreshExternalState()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            refreshExternalState()
        }
    }

    private func reportNaturalHeight() {
        guard rootHeight > 0, calendarsViewportHeight > 0, calendarsContentHeight > 0 else { return }
        let chromeHeight = rootHeight - calendarsViewportHeight
        guard chromeHeight > 0 else { return }
        onNaturalHeightChange?(chromeHeight + calendarsContentHeight)
    }

    private var countUpBinding: Binding<Bool> {
        Binding(
            get: { model.inProgressMode == .elapsed },
            set: { model.inProgressMode = $0 ? .elapsed : .remaining }
        )
    }

    private var dayStartBinding: Binding<Date> {
        Binding(
            get: { MenuBarSummary.referenceTimeDate(minutes: model.dayStartMinutes) },
            set: { date in
                model.dayStartMinutes = MenuBarSummary.minutesSinceMidnight(of: date)
            }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchStatus == .enabled },
            set: { enabled in
                do {
                    launchStatus = try LaunchAtLogin.set(enabled)
                    launchError = nil
                } catch {
                    launchStatus = LaunchAtLogin.status
                    launchError = error.localizedDescription
                }
            }
        )
    }

    private func refreshExternalState() {
        store.refreshAccess()
        launchStatus = LaunchAtLogin.status
        if launchStatus == .enabled || launchStatus == .notRegistered {
            launchError = nil
        }
    }

    private static var versionLabel: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? "What's Next"
        if let build, !build.isEmpty {
            return "\(name) \(short) (\(build))"
        }
        return "\(name) \(short)"
    }
}

private struct SettingsSection<Content: View>: View {
    let title: String
    var footer: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .padding(.leading, 4)
            content()
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
        }
    }
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity)
            .background(
                Color(nsColor: .controlBackgroundColor).opacity(0.6),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
            )
    }
}

private struct CalendarRow: View {
    let calendar: MeetingCalendar

    private var store: CalendarStore { AppModel.shared.store }

    var body: some View {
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
            Spacer()
            Toggle("", isOn: binding)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .accessibilityLabel("Include \(calendar.title)")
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

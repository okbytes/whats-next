import AppKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    var onNaturalHeightChange: ((CGFloat) -> Void)? = nil

    @State private var launchStatus = LaunchAtLogin.status
    @State private var launchError: String?

    private var model: AppModel { AppModel.shared }
    private var store: CalendarStore { model.store }

    var body: some View {
        @Bindable var model = model
        Form {
            accessSection

            Section {
                Toggle("Show titles", isOn: $model.showTitles)
                DatePicker(
                    "Day starts at",
                    selection: dayStartBinding,
                    displayedComponents: .hourAndMinute
                )
                .datePickerStyle(.stepperField)
                Toggle("Launch at login", isOn: launchAtLoginBinding)
                launchDetail
            }

            calendarSections
        }
        .formStyle(.grouped)
        .onScrollGeometryChange(for: CGFloat.self) {
            $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom
        } action: { _, height in
            onNaturalHeightChange?(height)
        }
        .onAppear {
            refreshExternalState()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) {
            _ in
            refreshExternalState()
        }
    }

    @ViewBuilder private var accessSection: some View {
        switch store.access {
        case .granted:
            EmptyView()
        case .notDetermined:
            Section {
                LabeledContent {
                    Button("Allow Access…") { model.requestAccess() }
                } label: {
                    Text("Calendar access is needed")
                    Text("Events are read locally and never leave this Mac.")
                }
            }
        case .denied:
            Section {
                LabeledContent {
                    Button("Open System Settings…") { CalendarStore.openCalendarSettings() }
                } label: {
                    Text("Calendar access is off")
                    Text("Allow it in Privacy & Security.")
                }
            }
        }
    }

    @ViewBuilder private var launchDetail: some View {
        if launchStatus == .requiresApproval {
            LabeledContent("Approval needed") {
                HStack {
                    Button("Cancel") { setLaunchAtLogin(false) }
                    Button("Open Login Items…") { LaunchAtLogin.openLoginItemsSettings() }
                }
            }
        } else if let launchError {
            Text(launchError)
                .font(.callout)
                .foregroundStyle(.red)
        }
    }

    @ViewBuilder private var calendarSections: some View {
        let accounts = Self.accounts(in: store.calendars)
        ForEach(accounts, id: \.name) { account in
            Section(account.name) {
                ForEach(account.calendars) { calendar in
                    CalendarRow(calendar: calendar)
                }
            }
        }
        Section {
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if !store.calendars.isEmpty {
                    Text("New calendars are included automatically.")
                }
                Text(Self.versionLabel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// `store.calendars` is already sorted by title, so each account keeps that order.
    private static func accounts(
        in calendars: [MeetingCalendar]
    ) -> [(name: String, calendars: [MeetingCalendar])] {
        Dictionary(grouping: calendars, by: \.accountName)
            .map { (name: $0.key, calendars: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
            set: { setLaunchAtLogin($0) }
        )
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            launchStatus = try LaunchAtLogin.set(enabled)
            launchError = nil
        } catch {
            launchStatus = LaunchAtLogin.status
            launchError = error.localizedDescription
        }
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

private struct CalendarRow: View {
    let calendar: MeetingCalendar

    private var store: CalendarStore { AppModel.shared.store }

    var body: some View {
        Toggle(isOn: binding) {
            Label {
                Text(calendar.title)
            } icon: {
                Circle()
                    .fill(dotColor)
                    .frame(width: 10, height: 10)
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

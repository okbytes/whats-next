import Foundation

enum EventTitleMode: Int, CaseIterable, Identifiable, Sendable {
    case hideBusy = 0
    case timeOnly = 1
    case showTitles = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .hideBusy: "Hide “Busy”"
        case .timeOnly: "Time Only"
        case .showTitles: "Show Titles"
        }
    }

    var subtitle: String {
        switch self {
        case .hideBusy: "Hides “Busy” on published free/busy calendars; keeps real titles."
        case .timeOnly: "Always hides event titles in the menu bar and menu."
        case .showTitles: "Always shows event titles alongside times."
        }
    }

    func visibleTitle(for rawTitle: String) -> String? {
        switch self {
        case .timeOnly:
            return nil
        case .showTitles:
            let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .hideBusy:
            let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.caseInsensitiveCompare("busy") != .orderedSame else {
                return nil
            }
            return trimmed
        }
    }
}

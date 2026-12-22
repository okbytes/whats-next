import Foundation

@MainActor
@Observable
final class MeetingClock {
    private(set) var now = Date()

    @ObservationIgnored var onTick: (@MainActor () -> Void)?
    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        now = Date()
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.secondsToNextMinute()))
                guard !Task.isCancelled, let self else { return }
                self.now = Date()
                self.onTick?()
            }
        }
    }

    func refresh() {
        now = Date()
    }

    /// Small cushion past `:00` so minute ticks never wake at `:59.999` and double-tick.
    private static func secondsToNextMinute() -> TimeInterval {
        60 - Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60) + 0.05
    }
}

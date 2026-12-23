import Foundation
import os

/// Event-driven wakeup clock: sleeps until the exact next UI or day transition instead of polling.
@MainActor
@Observable
final class MeetingClock {
    private(set) var now = Date()

    @ObservationIgnored private let wakeLock = OSAllocatedUnfairLock<Task<Void, Never>?>(
        initialState: nil)
    @ObservationIgnored private var nextWakeProvider: (@MainActor (Date) -> Date?)?
    @ObservationIgnored private var onWake: (@MainActor (Date) -> Void)?

    /// Small cushion past exact boundaries so timers never fire 1ms early and double-tick.
    private static let boundaryCushion: TimeInterval = 0.05

    var isScheduled: Bool {
        wakeLock.withLock { $0 != nil }
    }

    func configure(
        nextWake: @escaping @MainActor (Date) -> Date?,
        onWake: @escaping @MainActor (Date) -> Void
    ) {
        self.nextWakeProvider = nextWake
        self.onWake = onWake
    }

    /// Updates `now` and arms the next wakeup (or stays idle when no future change is pending).
    func refreshAndSchedule(now: Date = Date()) {
        self.now = now
        reschedule()
    }

    /// Cancels any pending sleep and arms a single wakeup for the next state transition.
    func reschedule() {
        cancelTask()

        guard let target = nextWakeProvider?(now) else { return }

        let task = Task { [weak self] in
            let delay = max(
                Self.boundaryCushion, target.timeIntervalSince(Date()) + Self.boundaryCushion)
            do {
                try await Task.sleep(for: .seconds(delay), tolerance: .milliseconds(200))
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            self.clearTask()
            let current = Date()
            self.now = current
            self.onWake?(current)
            if !self.isScheduled {
                self.reschedule()
            }
        }
        wakeLock.withLock { $0 = task }
    }

    func stop() {
        cancelTask()
    }

    deinit {
        wakeLock.withLock {
            $0?.cancel()
            $0 = nil
        }
    }

    private func cancelTask() {
        wakeLock.withLock {
            $0?.cancel()
            $0 = nil
        }
    }

    private func clearTask() {
        wakeLock.withLock { $0 = nil }
    }
}

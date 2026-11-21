import Foundation

/// A main-actor heartbeat for hang tests (NFR-05, NFR-06; T-078).
///
/// A task on the main actor sleeps ``interval`` (10 ms) in a loop and records the
/// longest gap between two beats. Anything that holds the main thread (a blocking
/// read, a long layout pass, synchronous I/O) delays the next beat, so the maximum
/// gap is an upper bound on the longest main-thread stall while it ran: a gap of
/// ≥ 250 ms is a hang in Instruments' terms.
@MainActor
public final class MainThreadHeartbeat {
    public let interval: Duration
    /// The longest time between two beats (or start and the first beat).
    public private(set) var maxGap: Duration = .zero
    public private(set) var beats = 0
    private var last: ContinuousClock.Instant?
    private var task: Task<Void, Never>?

    public init(interval: Duration = .milliseconds(10)) {
        self.interval = interval
    }

    public var isRunning: Bool {
        task != nil
    }

    public func start() {
        guard task == nil else { return }
        maxGap = .zero
        beats = 0
        last = ContinuousClock.now
        let interval = interval
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let self else { return }
                beat()
            }
        }
    }

    /// Stops the heartbeat (counting the time since the last beat) and returns the
    /// maximum gap.
    @discardableResult
    public func stop() -> Duration {
        guard let task else { return maxGap }
        task.cancel()
        self.task = nil
        beat()
        last = nil
        return maxGap
    }

    private func beat() {
        let now = ContinuousClock.now
        if let last {
            maxGap = max(maxGap, now - last)
        }
        last = now
        beats += 1
    }
}

import ClipShared
import Foundation
import os

/// Removes expired items (F-63) on launch, every hour, and when an item's own time to
/// live ends.
///
/// - The global age limit is applied on launch and hourly only (F-63 AC1), never when
///   the setting changes: typing "30" must not delete everything older than 3 days.
/// - Dates come from `now` and waiting from the clock, which goes on while the Mac sleeps.
public actor ExpirySweeper {
    /// Between two sweeps with the global rule, in seconds.
    static let interval: TimeInterval = 3600
    /// The shortest wait, so a clock that is slightly off can't make it spin.
    static let shortestWait: TimeInterval = 1
    /// The wait after a sweep that failed.
    static let waitAfterFailure: TimeInterval = 60

    private let store: HistoryStore
    private let clock: any Clock<Duration>
    private let now: @Sendable () -> Date
    private let maximumAge: @Sendable () async -> TimeInterval?
    private let didRemove: @Sendable ([ItemID]) async -> Void
    private var nextFullSweep = Date.distantPast
    private var lastSweepFailed = false
    private var loop: Task<Void, Never>?
    private let logger = Log.logger(.store)

    /// - Parameters:
    ///   - maximumAge: the global rule in seconds ("older than N days"); `nil` = off.
    ///   - didRemove: called with the removed items, after they are gone.
    public init(
        store: HistoryStore,
        clock: any Clock<Duration>,
        now: @escaping @Sendable () -> Date = { Date() },
        maximumAge: @escaping @Sendable () async -> TimeInterval?,
        didRemove: @escaping @Sendable ([ItemID]) async -> Void
    ) {
        self.store = store
        self.clock = clock
        self.now = now
        self.maximumAge = maximumAge
        self.didRemove = didRemove
    }

    /// Sweeps now, then keeps sweeping until ``stop()``. Returns after the first sweep.
    public func start() async {
        guard loop == nil else { return }
        await sweep()
        startLoop()
    }

    /// Returns once a sweep that is running has finished, so quitting doesn't interrupt
    /// the overwriting of what it removed (F-65).
    public func stop() async {
        loop?.cancel()
        let running = loop
        loop = nil
        await running?.value
    }

    /// An item's time to live changed, or the Mac woke up: waits for the right time again.
    public func reschedule() {
        guard loop != nil else { return }
        startLoop()
    }

    /// Replaces the loop; the new one starts when a sweep of the old one has finished.
    private func startLoop() {
        let previous = loop
        previous?.cancel()
        loop = Task { [weak self] in
            await previous?.value
            while !Task.isCancelled {
                guard let self, await waitForNextSweep() else { return }
                await sweep()
            }
        }
    }

    /// `false` when cancelled.
    private func waitForNextSweep() async -> Bool {
        var wake = nextFullSweep
        do {
            if let next = try await store.nextExpiry() {
                wake = min(wake, next)
            }
        } catch {
            logger.error("reading the next expiry failed: \(String(describing: error), privacy: .public)")
        }
        let shortest = lastSweepFailed ? Self.waitAfterFailure : Self.shortestWait
        let seconds = min(max(wake.timeIntervalSince(now()), shortest), Self.interval)
        do {
            try await clock.sleep(for: .seconds(seconds))
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    private func sweep() async {
        let date = now()
        // Also due when the system clock was set back by more than an hour.
        let isFull = date >= nextFullSweep || nextFullSweep.timeIntervalSince(date) > Self.interval
        var cutoff: Date?
        if isFull {
            cutoff = await maximumAge().map { date.addingTimeInterval(-$0) }
            nextFullSweep = date.addingTimeInterval(Self.interval)
        }
        do {
            let removed = try await store.removeExpired(at: date, lastCopiedBefore: cutoff)
            lastSweepFailed = false
            guard !removed.isEmpty else { return }
            logger.info("expired \(removed.count, privacy: .public) items")
            await didRemove(removed)
        } catch {
            lastSweepFailed = true
            logger.error("removing expired items failed: \(String(describing: error), privacy: .public)")
        }
    }
}

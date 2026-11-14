/// Debounces `wal_checkpoint(TRUNCATE)` after deletions (ADR-0001): each request
/// restarts the delay, so a burst of deletes costs one checkpoint.
actor CheckpointScheduler {
    static let defaultDelay: Duration = .seconds(1)

    private let clock: any Clock<Duration>
    private let delay: Duration
    private let action: @Sendable () async -> Void
    /// The scheduled checkpoint, if any (tests await it).
    private(set) var pending: Task<Void, Never>?

    init(clock: any Clock<Duration>, delay: Duration = defaultDelay, action: @escaping @Sendable () async -> Void) {
        self.clock = clock
        self.delay = delay
        self.action = action
    }

    /// Runs the checkpoint `delay` after the last call.
    func schedule() {
        pending?.cancel()
        let clock = clock
        let delay = delay
        let action = action
        pending = Task {
            do {
                try await clock.sleep(for: delay)
            } catch {
                return // cancelled: superseded by a later request, or by close
            }
            await action()
        }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }
}

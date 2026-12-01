import os

/// A `Clock` that only moves when a test calls ``advance(by:)`` (architecture §11).
///
/// Sleepers resume, in deadline order, once the clock reaches their deadline.
/// Cancelling a sleeping task resumes it with `CancellationError`.
public final class ManualClock: Clock, Sendable {
    public struct Instant: InstantProtocol, Sendable {
        /// Time since the clock was created.
        public var offset: Duration

        public init(offset: Duration) {
            self.offset = offset
        }

        public func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        public func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        public static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        var deadline: Instant
        var continuation: CheckedContinuation<Void, any Error>?
    }

    private struct State {
        var now = Instant(offset: .zero)
        var nextID = 0
        var sleepers: [Int: Sleeper] = [:]
        /// Sleepers cancelled before their continuation was registered.
        var cancelledEarly: Set<Int> = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    public var now: Instant {
        state.withLock { $0.now }
    }

    public var minimumResolution: Duration {
        .zero
    }

    /// The number of tasks currently sleeping on this clock.
    public var sleeperCount: Int {
        state.withLock { $0.sleepers.count }
    }

    public func sleep(until deadline: Instant, tolerance _: Duration? = nil) async throws {
        try Task.checkCancellation()
        let id: Int? = state.withLock { state in
            guard deadline > state.now else { return nil }
            let id = state.nextID
            state.nextID += 1
            state.sleepers[id] = Sleeper(deadline: deadline, continuation: nil)
            return id
        }
        guard let id else { return }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let outcome: Result<Void, any Error>? = state.withLock { state in
                    if state.cancelledEarly.remove(id) != nil {
                        state.sleepers[id] = nil
                        return .failure(CancellationError())
                    }
                    guard state.sleepers[id] != nil else { return .success(()) }
                    if deadline <= state.now {
                        state.sleepers[id] = nil
                        return .success(())
                    }
                    state.sleepers[id]?.continuation = continuation
                    return nil
                }
                if let outcome {
                    continuation.resume(with: outcome)
                }
            }
        } onCancel: {
            let continuation: CheckedContinuation<Void, any Error>? = state.withLock { state in
                guard let sleeper = state.sleepers.removeValue(forKey: id) else { return nil }
                if sleeper.continuation == nil {
                    state.cancelledEarly.insert(id)
                }
                return sleeper.continuation
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock forward and resumes every sleeper whose deadline has been reached.
    public func advance(by duration: Duration) {
        let due: [CheckedContinuation<Void, any Error>] = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let now = state.now
            let ready = state.sleepers
                .filter { $0.value.deadline <= now && $0.value.continuation != nil }
                .sorted { $0.value.deadline < $1.value.deadline }
            for (id, _) in ready {
                state.sleepers[id] = nil
            }
            return ready.compactMap(\.value.continuation)
        }
        for continuation in due {
            continuation.resume()
        }
    }

    /// Waits (without advancing the clock) until at least `count` tasks are sleeping with
    /// a registered continuation, so a following ``advance(by:)`` wakes them. Returns
    /// whether they did within `timeout` of real time.
    ///
    /// The limit is real time, not a number of yields (T-121): a sleeper on the main
    /// actor can't register while the main thread is busy, and on CI that lasted 6–12 s.
    /// Giving up early let a following ``advance(by:)`` miss the sleeper, and the test
    /// then waited forever.
    @discardableResult
    public func waitForSleepers(_ count: Int = 1, timeout: Duration = .seconds(60)) async -> Bool {
        let realClock = ContinuousClock()
        let deadline = realClock.now.advanced(by: timeout)
        var yields = 0
        while true {
            let registered = state.withLock { $0.sleepers.values.count(where: { $0.continuation != nil }) }
            if registered >= count {
                return true
            }
            if realClock.now >= deadline {
                return false
            }
            yields += 1
            if yields.isMultiple(of: 1000) {
                // Lets a busy main thread finish without this loop taking a core.
                try? await Task.sleep(for: .milliseconds(1))
            } else {
                await Task.yield()
            }
        }
    }
}

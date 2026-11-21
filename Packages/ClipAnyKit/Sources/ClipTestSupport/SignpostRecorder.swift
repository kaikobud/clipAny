import ClipShared
import os

/// Collects the events a `PerfSignposter` observer sees, from any thread.
public final class SignpostRecorder: Sendable {
    private let state = OSAllocatedUnfairLock<[PerfSignpostEvent]>(initialState: [])

    public init() {}

    /// A signposter that reports to this recorder.
    public func signposter(config: AppConfig = .current) -> PerfSignposter {
        PerfSignposter(config: config) { [self] event in append(event) }
    }

    public func append(_ event: PerfSignpostEvent) {
        state.withLock { $0.append(event) }
    }

    public var events: [PerfSignpostEvent] {
        state.withLock { $0 }
    }

    /// The events of one interval kind, in order.
    public func events(_ interval: PerfInterval) -> [PerfSignpostEvent] {
        events.filter { $0.interval == interval }
    }

    /// The durations of `interval`, pairing each end with the earliest open begin.
    public func durations(_ interval: PerfInterval) -> [Duration] {
        var open: [ContinuousClock.Instant] = []
        var durations: [Duration] = []
        for event in events(interval) {
            switch event.phase {
            case .begin:
                open.append(event.time)
            case .end:
                guard !open.isEmpty else { continue }
                durations.append(event.time - open.removeFirst())
            }
        }
        return durations
    }

    public func removeAll() {
        state.withLock { $0.removeAll() }
    }
}

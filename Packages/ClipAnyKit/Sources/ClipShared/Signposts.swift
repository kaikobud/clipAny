import Foundation
import os

/// The performance intervals (architecture §6, §10; NFR-01, NFR-02, NFR-19). Each is
/// an `OSSignposter` interval of the same name in the `perf` category, visible in
/// Instruments' os_signpost and Points of Interest tools.
public enum PerfInterval: String, Sendable, CaseIterable {
    /// The popup hotkey (or status item click) until the first Core Animation commit
    /// after the panel is ordered front (NFR-01, §8 steps 1–6).
    case popupOpen
    /// A query change until its results are applied to the list (NFR-02).
    case searchKeystroke
    /// One copy through snapshot, build and the store's record transaction (NFR-05/06).
    case record
    /// Process start until the status item exists (NFR-19).
    case launchToStatusItem
    /// Process start until the first popup's first commit (NFR-19).
    case launchToFirstPopup
}

/// One begin or end of a ``PerfInterval``, as an observer of ``PerfSignposter`` sees
/// it. It carries no item content: only the interval and the time.
public struct PerfSignpostEvent: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case begin, end
    }

    public let interval: PerfInterval
    public let phase: Phase
    public let time: ContinuousClock.Instant

    public init(interval: PerfInterval, phase: Phase, time: ContinuousClock.Instant) {
        self.interval = interval
        self.phase = phase
        self.time = time
    }
}

/// An interval begun by ``PerfSignposter/begin(_:)``; pass it to ``PerfSignposter/end(_:)``.
///
/// `@unchecked`: every property is a constant, and `OSSignpostIntervalState` is only read
/// back by `endInterval`. The macOS 15 SDK (Xcode 16, the oldest CI toolchain) doesn't
/// mark that class `Sendable`; later SDKs do (T-116).
public struct PerfSignpostToken: @unchecked Sendable {
    public let interval: PerfInterval
    /// When the interval began.
    public let start: ContinuousClock.Instant
    let state: OSSignpostIntervalState
}

/// Emits the ``PerfInterval`` signposts through `OSSignposter(subsystem:category:)`
/// with the bundle identifier and the `perf` category (architecture §6).
///
/// Signposts carry **no item content**: only the interval's static name. An optional
/// observer sees every begin and end (tests and the performance tests read the times
/// from it); production passes none. A cheap value: create one per owner.
public struct PerfSignposter: Sendable {
    public typealias Observer = @Sendable (PerfSignpostEvent) -> Void

    /// The subsystem and category the signposts use.
    public let subsystem: String
    public let category: String
    private let signposter: OSSignposter
    private let observer: Observer?

    public init(config: AppConfig = .current, observer: Observer? = nil) {
        let identity = Log.identity(.perf, config: config)
        subsystem = identity.subsystem
        category = identity.category
        signposter = OSSignposter(subsystem: identity.subsystem, category: identity.category)
        self.observer = observer
    }

    /// Begins `interval`.
    public func begin(_ interval: PerfInterval) -> PerfSignpostToken {
        let id = signposter.makeSignpostID()
        let state: OSSignpostIntervalState = switch interval {
        case .popupOpen: signposter.beginInterval("popupOpen", id: id)
        case .searchKeystroke: signposter.beginInterval("searchKeystroke", id: id)
        case .record: signposter.beginInterval("record", id: id)
        case .launchToStatusItem: signposter.beginInterval("launchToStatusItem", id: id)
        case .launchToFirstPopup: signposter.beginInterval("launchToFirstPopup", id: id)
        }
        let now = ContinuousClock.now
        observer?(PerfSignpostEvent(interval: interval, phase: .begin, time: now))
        return PerfSignpostToken(interval: interval, start: now, state: state)
    }

    /// Ends the interval `token` began. Returns its duration.
    @discardableResult
    public func end(_ token: PerfSignpostToken) -> Duration {
        switch token.interval {
        case .popupOpen: signposter.endInterval("popupOpen", token.state)
        case .searchKeystroke: signposter.endInterval("searchKeystroke", token.state)
        case .record: signposter.endInterval("record", token.state)
        case .launchToStatusItem: signposter.endInterval("launchToStatusItem", token.state)
        case .launchToFirstPopup: signposter.endInterval("launchToFirstPopup", token.state)
        }
        let now = ContinuousClock.now
        observer?(PerfSignpostEvent(interval: token.interval, phase: .end, time: now))
        return now - token.start
    }
}

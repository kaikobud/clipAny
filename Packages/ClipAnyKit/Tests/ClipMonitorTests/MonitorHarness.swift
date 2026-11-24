import ClipHistory
import ClipShared
import ClipTestSupport
import Foundation
@testable import ClipMonitor

/// A frontmost app that never changes.
struct FixedFrontmost: FrontmostAppProviding {
    let app: AppIdentity?

    func current() -> AppIdentity? {
        app
    }
}

/// A `ClipboardMonitor` wired to a `FakePasteboard` (through the real
/// `PasteboardService`), a `ManualClock` and a real `HistoryStore`. Used by one test
/// at a time; not shared across tasks.
final class MonitorHarness {
    static let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    let fake = FakePasteboard()
    let clock = ManualClock()
    let service: PasteboardService
    let store: HistoryStore
    let monitor: ClipboardMonitor
    private var iterator: AsyncStream<MonitorEvent>.Iterator

    /// - Parameters:
    ///   - store: defaults to a new in-memory store.
    ///   - recorder: records instead of `store` (injected failures).
    init(
        rules: CaptureRules = CaptureRules(),
        store: HistoryStore? = nil,
        recorder: (any ClipRecording)? = nil,
        frontmost: AppIdentity? = nil,
        appName: @escaping @Sendable (String) -> String? = { _ in nil },
        signposts: PerfSignposter = PerfSignposter()
    ) throws {
        let fake = fake
        let clock = clock
        service = PasteboardService { fake }
        self.store = try store ?? HistoryStore.inMemory()
        monitor = ClipboardMonitor(
            pasteboard: service,
            recorder: recorder ?? self.store,
            frontmost: FixedFrontmost(app: frontmost),
            clock: clock,
            rules: rules,
            now: { MonitorHarness.date(at: clock.now) },
            sourceResolver: SourceAppResolver(appName: appName),
            signposts: signposts
        )
        iterator = monitor.events.makeAsyncIterator()
    }

    /// The wall-clock time the monitor stamps at a manual-clock instant.
    static func date(at instant: ManualClock.Instant) -> Date {
        let parts = instant.offset.components
        return epoch.addingTimeInterval(Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
    }

    var currentDate: Date {
        Self.date(at: clock.now)
    }

    /// The next event; the suite's time limit bounds the wait.
    func nextEvent() async -> MonitorEvent? {
        await iterator.next()
    }

    /// Waits until the polling loop sleeps on the clock again, i.e. the tick in flight
    /// (if any) has finished. Only for a running, awake monitor.
    func settle() async {
        for _ in 0 ..< 1000 where clock.sleeperCount == 0 {
            await clock.waitForSleepers(1)
        }
    }

    /// Advances the clock and waits for the tick it triggers (if any) to finish.
    func advance(_ duration: Duration) async {
        await settle()
        clock.advance(by: duration)
        await settle()
    }

    func titles() async throws -> [String] {
        try await store.summaries(sort: .lastCopied).map(\.title)
    }
}

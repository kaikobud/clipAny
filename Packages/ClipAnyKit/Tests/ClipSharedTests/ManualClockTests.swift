import ClipTestSupport
import Foundation
import Testing

struct ManualClockTests {
    @Test func testSleepResumesOnAdvance() async throws {
        let clock = ManualClock()
        let sleeper = Task {
            try await clock.sleep(for: .seconds(1))
            return clock.now
        }
        await clock.waitForSleepers(1)
        #expect(clock.sleeperCount == 1)

        clock.advance(by: .milliseconds(500))
        #expect(clock.sleeperCount == 1)

        clock.advance(by: .milliseconds(500))
        let wokeAt = try await sleeper.value
        #expect(wokeAt.offset == .seconds(1))
        #expect(clock.sleeperCount == 0)
    }

    @Test func testPastDeadlineReturnsImmediately() async throws {
        let clock = ManualClock()
        clock.advance(by: .seconds(5))
        try await clock.sleep(until: clock.now.advanced(by: .seconds(-1)))
        try await clock.sleep(for: .zero)
        #expect(clock.sleeperCount == 0)
    }

    @Test func testSleepersWakeInDeadlineOrder() async throws {
        let clock = ManualClock()
        let short = Task { try await clock.sleep(for: .seconds(1)) }
        let long = Task { try await clock.sleep(for: .seconds(3)) }
        await clock.waitForSleepers(2)

        clock.advance(by: .seconds(2))
        try await short.value
        #expect(clock.sleeperCount == 1)

        clock.advance(by: .seconds(1))
        try await long.value
        #expect(clock.sleeperCount == 0)
    }

    @Test func testCancellationThrows() async {
        let clock = ManualClock()
        let sleeper = Task { try await clock.sleep(for: .seconds(10)) }
        await clock.waitForSleepers(1)
        sleeper.cancel()
        await #expect(throws: CancellationError.self) { try await sleeper.value }
        #expect(clock.sleeperCount == 0)
    }

    @Test func testCancelledBeforeSleepingThrows() async {
        let clock = ManualClock()
        let sleeper = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await clock.sleep(for: .seconds(10))
        }
        await #expect(throws: CancellationError.self) { try await sleeper.value }
        #expect(clock.sleeperCount == 0)
    }

    /// T-121: a sleeper on the main actor can't register while the main thread is busy
    /// (on CI, off-screen rendering held it for 6–12 s). `waitForSleepers` must outlast
    /// that instead of giving up after a fixed number of yields, or a following
    /// `advance(by:)` misses the sleeper and the test waits forever.
    @Test func testWaitForSleepersOutlastsAStalledMainThread() async throws {
        let clock = ManualClock()
        // Queued first, so the sleeper below can only start once this has run.
        DispatchQueue.main.async { Thread.sleep(forTimeInterval: 2) }
        let sleeper = Task { @MainActor in try await clock.sleep(for: .seconds(1)) }
        defer { sleeper.cancel() }

        await clock.waitForSleepers(1)

        try #require(clock.sleeperCount == 1, "waitForSleepers returned before the sleeper registered")
        clock.advance(by: .seconds(1))
        try await sleeper.value
    }
}

import ClipTestSupport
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
}

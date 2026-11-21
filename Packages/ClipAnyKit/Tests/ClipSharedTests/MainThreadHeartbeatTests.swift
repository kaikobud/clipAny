import ClipTestSupport
import Foundation
import Testing

/// The hang detector of the T-078 performance tests.
@MainActor
struct MainThreadHeartbeatTests {
    /// Blocking the main thread for 300 ms shows up as a gap of at least 300 ms;
    /// an idle main actor keeps beating.
    @Test(.timeLimit(.minutes(1)))
    func testBlockedMainThreadShowsAsGap() async throws {
        let heartbeat = MainThreadHeartbeat()
        #expect(heartbeat.interval == .milliseconds(10))
        heartbeat.start()
        #expect(heartbeat.isRunning)
        try await Task.sleep(for: .milliseconds(100))
        #expect(heartbeat.beats >= 2, "an idle main actor beats")

        Self.blockMainThread(for: 0.3)
        try await Task.sleep(for: .milliseconds(50))
        let gap = heartbeat.stop()
        #expect(!heartbeat.isRunning)
        #expect(gap >= .milliseconds(300))
        #expect(heartbeat.maxGap == gap)
        #expect(heartbeat.stop() == gap, "stopping twice changes nothing")

        heartbeat.start()
        #expect(heartbeat.maxGap == .zero, "a restart begins a new measurement")
        heartbeat.stop()
    }

    /// Holds the calling (main) thread, as a synchronous stall in the app would.
    private static func blockMainThread(for seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }
}

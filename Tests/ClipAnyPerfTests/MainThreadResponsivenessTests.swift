import AppKit
import ClipShared
import XCTest
@testable import ClipAnyApp

/// NFR-05: 100 rapid copies, polled every 100 ms, never stall the main thread for
/// 250 ms × `PERF_BUDGET_MULTIPLIER` or more.
///
/// The app is the full composition root over the standard 1,000-item fixture
/// (`PerfHarness`: on-disk temporary history, a uniquely named private pasteboard,
/// the real monitor and clock). A main-actor heartbeat (10 ms) records the longest
/// gap while another app copies 100 distinct texts, each once the previous one is
/// in the list and at least 100 ms after it. Every copy goes through snapshot,
/// build, record, the search index and the list, as in the running app. The Main
/// Thread Checker is on for the Performance plan.
@MainActor
final class MainThreadResponsivenessTests: XCTestCase {
    private var harness: PerfHarness?

    override func setUp() async throws {
        let harness = try await PerfHarness()
        self.harness = harness
        try await harness.load(PerfFixtures.standard())
        await harness.start(expectingRows: 1000)
    }

    override func tearDown() async throws {
        await harness?.tearDown()
        harness = nil
    }

    func testHundredRapidCopiesNoHangOver250ms() async throws {
        let harness = try XCTUnwrap(harness)
        let settings = harness.environment.settings
        settings.historySize = 9999 // keep every copy (the default 200 would evict)
        settings.checkIntervalMs = 100 // the fastest poll a user can set
        try await Task.sleep(for: .milliseconds(300)) // the monitor picks up the rules
        let viewModel = harness.environment.viewModel

        let heartbeat = MainThreadHeartbeat()
        heartbeat.start()
        var latencies: [Double] = []
        var previous = ContinuousClock.now - .seconds(1)
        let start = ContinuousClock.now
        for index in 0 ..< 100 {
            let since = ContinuousClock.now - previous
            if since < .milliseconds(100) {
                try await Task.sleep(for: .milliseconds(100) - since)
            }
            previous = ContinuousClock.now
            await harness.copyOffMain("rapid copy \(index) \(UUID().uuidString)")
            let shown = await harness.waitUntil(timeout: 3) { viewModel.rows.count == 1001 + index }
            guard shown else {
                heartbeat.stop()
                return XCTFail("copy \(index) never reached the list")
            }
            latencies.append(PerfStatistics.milliseconds(ContinuousClock.now - previous))
        }
        let total = PerfStatistics.milliseconds(ContinuousClock.now - start)
        let maxGap = PerfStatistics.milliseconds(heartbeat.stop())

        let records = harness.signposts.durations(.record).map(PerfStatistics.milliseconds)
        let budget = PerfBudget.scaled(PerfBudget.hangMilliseconds)
        PerfReport.record("rapidCopies", [
            ("copies", "\(latencies.count)"),
            ("max_main_gap_ms", PerfReport.format(maxGap)),
            ("heartbeats", "\(heartbeat.beats)"),
            ("copy_to_row_p50_ms", PerfReport.format(PerfStatistics.median(latencies) ?? 0)),
            ("copy_to_row_p95_ms", PerfReport.format(PerfStatistics.percentile(95, of: latencies) ?? 0)),
            ("record_p95_ms", PerfReport.format(PerfStatistics.percentile(95, of: records) ?? 0)),
            ("total_s", PerfReport.format(total / 1000)),
            ("budget_ms", PerfReport.format(budget)),
            ("multiplier", PerfReport.format(PerfBudget.multiplier())),
        ])
        XCTAssertEqual(viewModel.rows.count, 1100, "all 100 copies were recorded")
        XCTAssertEqual(records.count, 100, "one record interval per copy")
        XCTAssertLessThan(maxGap, budget, "NFR-05: longest main-thread gap \(maxGap) ms during 100 rapid copies")
    }
}

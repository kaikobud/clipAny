import AppKit
import ClipPopupUI
import ClipShared
import XCTest
@testable import ClipAnyApp

/// NFR-01 (F-08 AC1 timing): with the standard 1,000-item fixture (900 text, 100
/// images) the popup opens in under 100 ms × `PERF_BUDGET_MULTIPLIER`, median of 50.
///
/// One opening is the product's `popupOpen` signpost: from `PopupController.open`
/// until right after the first Core Animation commit that shows the panel
/// (architecture §8 steps 2–6). The view model already holds the live summaries
/// (it stays subscribed while closed), as in the running app.
@MainActor
final class PopupOpenPerformanceTests: XCTestCase {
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

    func testPopupOpensUnder100msMedianWith1000Items() throws {
        let harness = try XCTUnwrap(harness)
        XCTAssertEqual(harness.environment.viewModel.rows.count, 1000)
        XCTAssertEqual(harness.environment.viewModel.rows.count { $0.summary.kind == .image }, 100)

        // Warm-up: the first opening builds the hosting view's rows once.
        XCTAssertNotNil(openAndClose(harness), "warm-up opening never committed")

        var samples: [Double] = []
        for _ in 0 ..< 50 {
            guard let duration = openAndClose(harness) else {
                return XCTFail("an opening never reached its first commit")
            }
            samples.append(PerfStatistics.milliseconds(duration))
        }
        let median = try XCTUnwrap(PerfStatistics.median(samples))
        let p95 = try XCTUnwrap(PerfStatistics.percentile(95, of: samples))
        let budget = PerfBudget.scaled(PerfBudget.popupOpenMilliseconds)
        PerfReport.record("popupOpen", [
            ("iterations", "\(samples.count)"),
            ("median_ms", PerfReport.format(median)),
            ("p95_ms", PerfReport.format(p95)),
            ("max_ms", PerfReport.format(samples.max() ?? 0)),
            ("budget_ms", PerfReport.format(budget)),
            ("multiplier", PerfReport.format(PerfBudget.multiplier())),
        ])
        XCTAssertLessThan(median, budget, "NFR-01: median popup open \(median) ms (p95 \(p95) ms) over \(samples.count) runs")

        // Also reported through XCTest's own clock metric (not the gate).
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTClockMetric()], options: options) {
            _ = openAndClose(harness)
        }
    }

    /// F-66 AC1: right after a 60 MB copy is skipped (the defaults: 50 MB, Skip), the
    /// popup still opens in under 100 ms (median), shows the notice, and lists nothing new.
    func testPopupUnder100msAfterOversizeCopy() async throws {
        let harness = try XCTUnwrap(harness)
        XCTAssertNotNil(openAndClose(harness), "warm-up opening never committed")
        let handled = harness.environment.capture.handledEventCount
        let copied = ContinuousClock.now
        await harness.copyOffMain(String(repeating: "x", count: 60 * 1_048_576))
        await harness.environment.monitor?.tick()
        // Reading 60 MB from the real pasteboard takes long (off the main thread); the
        // time is reported, the popup's own timing is the gate.
        let skipped = await harness.waitUntil(timeout: 180) { harness.environment.capture.handledEventCount > handled }
        let handling = ContinuousClock.now - copied
        XCTAssertTrue(skipped, "the oversize copy was handled within 3 minutes")

        let before = harness.signposts.durations(.popupOpen).count
        harness.popup.open(from: .hotkey)
        XCTAssertTrue(spinRunLoop { harness.signposts.durations(.popupOpen).count > before })
        let first = try XCTUnwrap(harness.signposts.durations(.popupOpen).last)
        XCTAssertEqual(harness.environment.viewModel.notice, .copyTooLarge(limitMB: 50))
        XCTAssertEqual(harness.environment.viewModel.rows.count, 1000, "nothing was recorded")
        harness.popup.close(reason: .escape)
        spinRunLoop(timeout: 0.05) { false }

        var samples = [PerfStatistics.milliseconds(first)]
        for _ in 0 ..< 20 {
            try samples.append(PerfStatistics.milliseconds(XCTUnwrap(openAndClose(harness))))
        }
        let median = try XCTUnwrap(PerfStatistics.median(samples))
        let budget = PerfBudget.scaled(PerfBudget.popupOpenMilliseconds)
        PerfReport.record("popupOpenAfterOversizeCopy", [
            ("iterations", "\(samples.count)"),
            ("copy_handled_ms", PerfReport.format(PerfStatistics.milliseconds(handling))),
            ("first_ms", PerfReport.format(samples[0])),
            ("median_ms", PerfReport.format(median)),
            ("max_ms", PerfReport.format(samples.max() ?? 0)),
            ("budget_ms", PerfReport.format(budget)),
        ])
        XCTAssertLessThan(median, budget, "F-66 AC1: median popup open \(median) ms after a 60 MB copy")
    }

    /// Opens the popup as the hotkey does, waits for the `popupOpen` interval to end
    /// at the first commit, then closes it and lets the run loop settle. Returns the
    /// interval's duration, `nil` if it never ended.
    private func openAndClose(_ harness: PerfHarness) -> Duration? {
        let before = harness.signposts.durations(.popupOpen).count
        harness.popup.open(from: .hotkey)
        let committed = spinRunLoop { harness.signposts.durations(.popupOpen).count > before }
        let duration = harness.signposts.durations(.popupOpen).last
        harness.popup.close(reason: .escape)
        spinRunLoop(timeout: 0.05) { false }
        return committed ? duration : nil
    }
}

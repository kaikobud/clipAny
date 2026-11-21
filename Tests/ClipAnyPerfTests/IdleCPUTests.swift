import AppKit
import ClipShared
import XCTest
@testable import ClipAnyApp

/// NFR-03: with the popup closed and the clipboard polled every 500 ms, the app uses
/// under 1% × `PERF_BUDGET_MULTIPLIER` of one CPU, averaged over `IDLE_CPU_SECONDS`
/// (60 s by default, 600 s in the nightly job).
///
/// The app under test is the full composition root (`PerfHarness`): its real
/// `ClipboardMonitor` polls, on the real `ContinuousClock` at the default interval,
/// a **uniquely named private pasteboard**, never the general one, so nothing the
/// person at the Mac copies meanwhile is read. The polling cost is the same: one
/// `changeCount` read per tick. The test host's own environment stops its monitor
/// for the window, so exactly one monitor polls. No UI is opened.
///
/// CPU is the whole process's (`getrusage` and `task_info`), so the test host's idle
/// AppKit, XCTest and every other thread count against the budget too.
@MainActor
final class IdleCPUTests: XCTestCase {
    private var harness: PerfHarness?

    override func setUp() async throws {
        let harness = try await PerfHarness()
        self.harness = harness
        await harness.start(expectingRows: 0)
        await AppEnvironment.current?.waitUntilReady()
        await AppEnvironment.current?.monitor?.stop()
    }

    override func tearDown() async throws {
        await harness?.tearDown()
        harness = nil
        await AppEnvironment.current?.monitor?.start()
    }

    func testIdleCPUBelowOnePercent() async throws {
        let harness = try XCTUnwrap(harness)
        let window = try XCTUnwrap(PerfEnvironment.idleCPUSeconds(), "\(PerfEnvironment.idleCPUSecondsKey) must be a positive number")
        let environment = harness.environment
        XCTAssertEqual(environment.settings.checkIntervalMs, 500, "the default poll interval")
        let monitor = try XCTUnwrap(environment.monitor)
        let running = await monitor.isRunning
        XCTAssertTrue(running)
        XCTAssertFalse(harness.popup.isOpen)
        XCTAssertNotEqual(harness.pasteboardName, NSPasteboard.Name.general)
        let hostRunning = await AppEnvironment.current?.monitor?.isRunning ?? false
        XCTAssertFalse(hostRunning, "only the app under test polls")

        // Let start-up work (index build, first summaries) finish first.
        try await Task.sleep(for: .seconds(2))
        let before = try XCTUnwrap(ProcessMetrics.cpuTime())
        let start = ContinuousClock.now
        try await Task.sleep(for: .seconds(window))
        let wall = PerfStatistics.milliseconds(ContinuousClock.now - start) / 1000
        let after = try XCTUnwrap(ProcessMetrics.cpuTime())

        let rusagePercent = (after.rusage - before.rusage) / wall * 100
        let taskPercent = (after.task - before.task) / wall * 100
        let percent = max(rusagePercent, taskPercent)
        let budget = PerfBudget.scaled(PerfBudget.idleCPUPercent)
        PerfReport.record("idleCPU", [
            ("window_s", PerfReport.format(wall, digits: 1)),
            ("cpu_s_rusage", PerfReport.format(after.rusage - before.rusage, digits: 3)),
            ("cpu_s_task", PerfReport.format(after.task - before.task, digits: 3)),
            ("percent_rusage", PerfReport.format(rusagePercent, digits: 3)),
            ("percent_task", PerfReport.format(taskPercent, digits: 3)),
            ("budget_percent", PerfReport.format(budget)),
            ("multiplier", PerfReport.format(PerfBudget.multiplier())),
        ])

        // The monitor really was polling all along: a copy is recorded within a second.
        XCTAssertFalse(harness.popup.isOpen)
        XCTAssertTrue(harness.signposts.events(.popupOpen).isEmpty, "the popup never opened")
        harness.pasteboard.clearContents()
        harness.pasteboard.setString("idle check \(UUID().uuidString)", forType: .string)
        let recorded = await harness.waitUntil(timeout: 2) { harness.environment.viewModel.rows.count == 1 }
        XCTAssertTrue(recorded, "the monitor recorded a copy on the private pasteboard after the window")

        XCTAssertLessThan(percent, budget, "NFR-03: \(percent)% CPU over \(wall) s idle")
    }
}

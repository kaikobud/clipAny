import ClipHistory
import ClipMonitor
import ClipSearch
import ClipShared
import XCTest

/// Proves the XCTest `measure` harness runs inside the package and that the
/// modules under performance test link into it.
final class PerfKitSmokeTests: XCTestCase {
    func testHarnessRuns() {
        let names = [ClipSharedModule.name, ClipSearchModule.name, ClipHistoryModule.name, ClipMonitorModule.name]
        var joined = ""
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTClockMetric()], options: options) {
            joined = names.joined(separator: ",")
        }
        XCTAssertEqual(joined, "ClipShared,ClipSearch,ClipHistory,ClipMonitor")
    }
}

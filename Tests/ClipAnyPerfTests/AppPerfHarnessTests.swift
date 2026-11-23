import ClipShared
import XCTest

/// Proves the app-hosted XCTest performance harness runs (Performance test plan).
/// The real NFR budget tests arrive with T-074…T-080.
final class AppPerfHarnessTests: XCTestCase {
    func testMeasureHarnessRunsInsideTheApp() {
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        var hostBundleID: String?
        measure(metrics: [XCTClockMetric()], options: options) {
            hostBundleID = Bundle.main.bundleIdentifier
        }
        XCTAssertNotNil(hostBundleID)
        XCTAssertNotEqual(hostBundleID, AppConfig.fallback.bundleIdentifier, "the host never uses the release preferences")
    }
}

import AppKit
import XCTest

/// NFR-19: XCTest's own launch metric for clipAny with the cold-start history (9,999
/// text items and 100 images). Run by the Performance plan (`make perf`, nightly);
/// the Unit plan skips it.
///
/// The fixture is built here, in a temporary directory, and every launch the metric
/// makes carries the same isolation: the app's `XCUIApplication` holds the DEBUG
/// UI-test mode argument, `CLIPANY_DATA_DIR` (the fixture) and a uniquely named
/// private pasteboard (`UITestApp`), and `-historySize 9999`. The metric relaunches
/// the app for each iteration with exactly those arguments and environment.
final class LaunchPerformanceUITests: XCTestCase {
    @MainActor
    func testLaunchMetric() async throws {
        let fixture = try await ColdStartFixture.build()
        defer { fixture.remove() }
        let harness = UITestApp(openPopup: false, extraArguments: ["-historySize", "9999"])
        defer { harness.tearDown() }
        let app = harness.app
        app.launchEnvironment["CLIPANY_DATA_DIR"] = fixture.directory.url.path
        XCTAssertEqual(app.launchArguments.prefix(2), ["-ClipAnyUITestMode", "YES"])
        XCTAssertEqual(fixture.itemCount, 10099)

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            app.launch()
        }
        XCTAssertEqual(app.launchEnvironment["CLIPANY_DATA_DIR"], fixture.directory.url.path, "every launch used the fixture")
    }
}

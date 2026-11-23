import AppKit
import ClipHistory
import XCTest

/// NFR-19: XCTest's own launch metric for clipAny with the cold-start history (9,999
/// text items and 100 images). Run by the Performance plan (`make perf`, nightly);
/// the Unit plan skips it.
///
/// XCTest doesn't let a test read its metrics, and on some hosts
/// `XCTApplicationLaunchMetric` records fewer samples than iterations, or none, while
/// the test passes. So the test proves every launch itself: each time the measured
/// block runs, the app it launched must have logged its own launch
/// (`CLIPANY_LAUNCH_SIGNPOST_LOG`) and reached its status item in it, running with
/// the history size it was given. Afterwards the store still holds every item.
///
/// The fixture is built here, in a temporary directory, and every launch the metric
/// makes carries the same isolation: the app's `XCUIApplication` holds the DEBUG
/// UI-test mode argument, `CLIPANY_DATA_DIR` (the fixture) and a uniquely named
/// private pasteboard (`UITestApp`). The metric relaunches the app for each iteration
/// with exactly those arguments and environment.
final class LaunchPerformanceUITests: XCTestCase {
    private static let iterations = 5

    @MainActor
    func testLaunchMetric() async throws {
        let fixture = try await ColdStartFixture.build()
        defer { fixture.remove() }
        let logs = try TempDataDirectory()
        defer { logs.remove() }
        let log = logs.url.appendingPathComponent("launches.log")
        // A typed property-list value: `SettingsStore` ignores a string.
        let harness = UITestApp(openPopup: false, extraArguments: ["-historySize", "<integer>9999</integer>"])
        defer { harness.tearDown() }
        let app = harness.app
        app.launchEnvironment["CLIPANY_DATA_DIR"] = fixture.directory.url.path
        app.launchEnvironment["CLIPANY_LAUNCH_SIGNPOST_LOG"] = log.path
        XCTAssertEqual(app.launchArguments.prefix(2), ["-ClipAnyUITestMode", "YES"])
        XCTAssertEqual(fixture.itemCount, 10099)

        var launches = 0
        let options = XCTMeasureOptions()
        options.iterationCount = Self.iterations
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            app.launch()
            launches += 1
        }
        app.terminate()

        XCTAssertGreaterThanOrEqual(launches, Self.iterations, "the metric launched the app for every iteration")
        let recorded = LoggedLaunch.all(in: (try? String(contentsOf: log, encoding: .utf8)) ?? "")
        XCTAssertEqual(recorded.count, launches, "every launch logged itself")
        for (number, launch) in recorded.enumerated() {
            let statusItem = try XCTUnwrap(launch.statusItem, "launch \(number + 1) never reached its status item")
            XCTAssertGreaterThan(statusItem, 0)
            XCTAssertEqual(launch.historySize, 9999, "launch \(number + 1) runs with the history size it was given")
        }
        XCTContext.runActivity(named: "status item after \(recorded.compactMap(\.statusItem)) ms, \(launches) launches") { _ in }

        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        let store = try await HistoryStore.openOnDisk(paths: fixture.directory.paths)
        let items = try await store.summaries(sort: .lastCopied).count
        try await store.close()
        XCTAssertEqual(items, fixture.itemCount, "the launches lost no item")
    }
}

/// One launch in the app's launch log (`LaunchSignpostLog`): it starts at `exec`.
private struct LoggedLaunch {
    /// Milliseconds from the process start to the status item; `nil` if it never got there.
    var statusItem: Double?
    var historySize: Int?

    static func all(in log: String) -> [LoggedLaunch] {
        var launches: [LoggedLaunch] = []
        for line in log.split(separator: "\n") {
            let words = line.split(separator: " ")
            if words.first == "exec" {
                launches.append(LoggedLaunch())
            }
            guard words.count == 3, !launches.isEmpty else { continue }
            if line.hasPrefix("launchToStatusItem end ") {
                launches[launches.count - 1].statusItem = Double(words[2])
            } else if line.hasPrefix("value historySize ") {
                launches[launches.count - 1].historySize = Int(words[2])
            }
        }
        return launches
    }
}

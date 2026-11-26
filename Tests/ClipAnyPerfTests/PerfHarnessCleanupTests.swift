import Foundation
import XCTest
@testable import ClipAnyApp

/// T-104: a performance run leaves nothing in `~/Library/Preferences`.
///
/// Before the fix each ``PerfHarness`` kept its settings in a real
/// `com.clipany.app.perftests.<UUID>` suite and emptied it in its teardown, which left an
/// empty plist behind: four or five per run. Deleting the file in the teardown wasn't
/// enough (gate attempt 1), because the emptied domain is written out again when the test
/// host exits. The harness now keeps its settings in memory (``InMemoryDefaults``, whose own test
/// moved with it to `InMemoryDefaultsTests` in the package, T-112).
/// What happens at exit is checked by `make perf`, which counts the files before and
/// after the run.
@MainActor
final class PerfHarnessCleanupTests: XCTestCase {
    /// As the performance tests use it: started, a setting changed, the popup opened and
    /// closed. No file appears while it runs or for 3 s after the teardown.
    func testTearDownLeavesNoPreferencesFile() async throws {
        let harness = try await PerfHarness()
        let file = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Preferences/\(harness.suiteName).plist")
        await harness.start(expectingRows: 0)
        harness.environment.settings.historySize = 321
        XCTAssertEqual(harness.environment.settings.historySize, 321, "the setting is kept")
        harness.popup.open(from: .hotkey)
        harness.popup.close(reason: .escape)
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "a file was written while the harness ran")

        let tornDown = ContinuousClock.now
        await harness.tearDown()
        var seen: Duration?
        while seen == nil, ContinuousClock.now - tornDown < .seconds(3) {
            if FileManager.default.fileExists(atPath: file.path) {
                seen = ContinuousClock.now - tornDown
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(seen, "\(file.lastPathComponent) appeared after the teardown")
    }
}

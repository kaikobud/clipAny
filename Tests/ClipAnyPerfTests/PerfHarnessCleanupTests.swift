import Foundation
import XCTest

/// T-104: a performance run leaves nothing in `~/Library/Preferences`. Each
/// ``PerfHarness`` keeps its settings in a throwaway `com.clipany.app.perftests.<UUID>`
/// suite; its ``PerfHarness/tearDown()`` must remove the suite's file, not only empty it.
@MainActor
final class PerfHarnessCleanupTests: XCTestCase {
    func testTearDownLeavesNoPreferencesFile() async throws {
        let harness = try await PerfHarness()
        let file = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Preferences/\(harness.suiteName).plist")
        // Something in the suite, so the file exists before the teardown.
        let suite = try XCTUnwrap(UserDefaults(suiteName: harness.suiteName))
        suite.set(true, forKey: "perfHarnessCleanupProbe")
        CFPreferencesAppSynchronize(harness.suiteName as CFString)
        let written = await Self.wait(seconds: 5) { FileManager.default.fileExists(atPath: file.path) }
        XCTAssertTrue(written, "the suite's file exists before the teardown: \(file.path)")

        await harness.tearDown()

        let removed = await Self.wait(seconds: 5) { !FileManager.default.fileExists(atPath: file.path) }
        XCTAssertTrue(removed, "the teardown leaves \(file.lastPathComponent) behind")
        // And it doesn't come back once the preferences daemon has caught up.
        try await Task.sleep(for: .seconds(2))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "\(file.lastPathComponent) came back after the teardown")
    }

    /// As the performance tests use it: started, with the popup opened and closed. The
    /// file must stay gone for 5 s after the teardown (gate attempt 1 found it rewritten
    /// empty after the teardown of every started harness).
    func testStartedHarnessLeavesNoPreferencesFile() async throws {
        let harness = try await PerfHarness()
        let file = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Preferences/\(harness.suiteName).plist")
        await harness.start(expectingRows: 0)
        harness.popup.open(from: .hotkey)
        harness.popup.close(reason: .escape)
        let written = await Self.wait(seconds: 5) { FileManager.default.fileExists(atPath: file.path) }

        let tornDown = ContinuousClock.now
        await harness.tearDown()

        var seen: [Duration] = []
        while ContinuousClock.now - tornDown < .seconds(5) {
            if FileManager.default.fileExists(atPath: file.path) {
                seen.append(ContinuousClock.now - tornDown)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        let when = seen.first.map { "first seen \($0) after the teardown, \(seen.count) samples" } ?? ""
        XCTAssertTrue(seen.isEmpty, "the file was there after the teardown (written before: \(written)): \(when)")
    }

    /// The file is named only for a perf suite: never the app's own preferences.
    func testPreferencesFileOnlyForPerfSuites() {
        let suite = "com.clipany.app.perftests.\(UUID().uuidString)"
        XCTAssertEqual(PerfHarness.preferencesFile(of: suite)?.lastPathComponent, "\(suite).plist")
        let others = [
            "com.clipany.app", "com.clipany.app.debug", "com.clipany.app.perftests.", "com.clipany.app.perftests.x",
            "com.clipany.app.perftests./../com.clipany.app",
        ]
        for name in others {
            XCTAssertNil(PerfHarness.preferencesFile(of: name), name)
        }
    }

    /// Polls `condition` every 100 ms for up to `seconds`.
    private static func wait(seconds: Double, until condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < deadline {
            if condition() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }
}

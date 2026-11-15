import AppKit
import XCTest

/// Launches clipAny for a UI test with DEBUG-only options (ADR-0012 §9): a throwaway
/// data directory, settings suite and named pasteboard, so a test never touches the
/// user's history, preferences or clipboard.
@MainActor
struct UITestApp {
    let app = XCUIApplication()
    /// The pasteboard the app monitors and writes in this test.
    let pasteboard: NSPasteboard
    let dataDirectory: URL

    init(seed: [String] = [], openPopup: Bool = true, openSettings: Bool = false, extraArguments: [String] = []) {
        let token = UUID().uuidString
        pasteboard = NSPasteboard(name: NSPasteboard.Name("com.clipany.uitests.\(token)"))
        pasteboard.clearContents()
        dataDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("clipany-uitest-\(token)", isDirectory: true)
        app.launchEnvironment["CLIPANY_DATA_DIR"] = dataDirectory.path
        app.launchEnvironment["CLIPANY_PASTEBOARD_NAME"] = pasteboard.name.rawValue
        app.launchArguments += ["-ClipAnyUITestMode", "YES"]
        if !seed.isEmpty {
            app.launchArguments += ["-ClipAnyUITestSeed", seed.joined(separator: "|")]
        }
        if openPopup {
            app.launchArguments += ["-ClipAnyUITestOpenPopup", "YES"]
        }
        if openSettings {
            app.launchArguments += ["-ClipAnyUITestOpenSettings", "YES"]
        }
        app.launchArguments += extraArguments
    }

    func launch() {
        app.launch()
    }

    func tearDown() {
        app.terminate()
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: dataDirectory)
    }

    // MARK: Popup

    /// Keys are sent to this element rather than to the app: XCTest computes the
    /// target's display from its frame, and an app whose only windows are the popup
    /// and status-bar windows has a degenerate frame on macOS 26+ (the runner aborted
    /// in `SLSGetDisplaysWithRect`).
    var searchField: XCUIElement {
        app.searchFields["popupSearchField"]
    }

    var rows: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "historyRow")
    }

    func row(containing text: String) -> XCUIElement {
        rows.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    var popup: XCUIElement {
        app.windows["popupPanel"]
    }

    /// Waits until `count` rows are listed.
    func waitForRowCount(_ count: Int, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate { _, _ in rows.count == count }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The plain text on the test pasteboard, waiting up to `timeout` for `expected`.
    func waitForPasteboardString(_ expected: String, timeout: TimeInterval = 5) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        var current = pasteboard.string(forType: .string)
        while current != expected, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            current = pasteboard.string(forType: .string)
        }
        return current
    }
}

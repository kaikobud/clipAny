import XCTest

/// The composed app end to end: the real monitor, store, index and popup (T-038).
final class EndToEndUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// F-01 AC1: with default settings (500 ms polling), a copy is listed as item 1
    /// within 1 s. The copy goes to the test's named pasteboard, which the app monitors
    /// instead of the user's clipboard.
    @MainActor
    func testCopyAppearsInPopupWithin1s() {
        let harness = UITestApp(seed: ["older item"])
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout), "the popup did not open")
        XCTAssertTrue(harness.waitForRowCount(1))

        let text = "alpha \(UUID().uuidString.prefix(8))"
        harness.pasteboard.clearContents()
        harness.pasteboard.setString(text, forType: .string)

        let row = harness.row(containing: text)
        XCTAssertTrue(row.waitForExistence(timeout: 1.0), "the copy was not listed within 1 s")
        XCTAssertTrue(harness.waitForRowCount(2))
        XCTAssertEqual(harness.rows.firstMatch.label.hasPrefix(text), true, "the copy is item 1")
    }
}

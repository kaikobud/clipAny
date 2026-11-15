import XCTest

/// The popup's list, search field and keyboard flow, end to end (T-033).
final class PopupUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// F-14 AC1: typing "inv" lists only "Invoice 2024", selected.
    @MainActor
    func testTypeToSearchFiltersList() {
        let harness = UITestApp(seed: ["Invoice 2024", "Receipt"])
        harness.launch()
        defer { harness.tearDown() }

        XCTAssertTrue(harness.searchField.waitForExistence(timeout: 10), "the popup's search field did not appear")
        XCTAssertTrue(harness.waitForRowCount(2), "expected the 2 seeded rows")

        harness.searchField.typeText("inv")

        XCTAssertTrue(harness.waitForRowCount(1), "typing \"inv\" should leave one row")
        let row = harness.row(containing: "Invoice 2024")
        XCTAssertTrue(row.exists)
        XCTAssertTrue(row.isSelected, "the only match is selected")
        XCTAssertFalse(harness.row(containing: "Receipt").exists)
    }

    /// F-19 AC1 and F-21 AC1: ↓ twice selects item 3; ↩ copies it and closes the popup.
    @MainActor
    func testArrowNavigationAndReturnCopies() {
        let token = UUID().uuidString.prefix(8)
        let items = ["first \(token)", "second \(token)", "third \(token)"]
        let harness = UITestApp(seed: items)
        harness.launch()
        defer { harness.tearDown() }

        XCTAssertTrue(harness.searchField.waitForExistence(timeout: 10), "the popup's search field did not appear")
        XCTAssertTrue(harness.waitForRowCount(3), "expected the 3 seeded rows")
        XCTAssertTrue(harness.row(containing: items[0]).isSelected, "item 1 is preselected")

        harness.searchField.typeKey(.downArrow, modifierFlags: [])
        harness.searchField.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(harness.row(containing: items[2]).isSelected, "↓ twice selects item 3")

        harness.searchField.typeKey(.return, modifierFlags: [])

        XCTAssertEqual(harness.waitForPasteboardString(items[2]), items[2], "↩ puts item 3 on the pasteboard")
        XCTAssertTrue(harness.searchField.waitForNonExistence(timeout: 5), "the popup closes after ↩")
    }
}

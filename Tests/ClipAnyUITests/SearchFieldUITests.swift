import XCTest

/// The popup's search field, end to end (T-053).
final class SearchFieldUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// F-17 AC3: with "Show search field: During search", the popup opens without a
    /// visible search field; typing "a" shows the field containing "a", and the list
    /// is filtered by it.
    @MainActor
    func testTypingAWithHiddenFieldShowsFieldWithA() {
        let harness = UITestApp(seed: ["apple pie", "cherry"], searchFieldDuringSearch: true)
        harness.launch()
        defer { harness.tearDown() }

        XCTAssertTrue(harness.waitForRowCount(2, timeout: UITestApp.appearanceTimeout), "the popup with its 2 seeded rows did not appear")
        XCTAssertFalse(harness.isSearchFieldShown, "no search field is shown when the popup opens (F-17 AC3)")

        harness.typeIntoPopup("a")

        XCTAssertTrue(harness.waitForSearchField(shown: true), "typing shows the search field")
        XCTAssertEqual(harness.searchField.value as? String, "a", "the field contains the typed \"a\"")
        XCTAssertTrue(harness.waitForRowCount(1), "the query \"a\" filters the list")
        XCTAssertTrue(harness.row(containing: "apple pie").exists)
    }
}

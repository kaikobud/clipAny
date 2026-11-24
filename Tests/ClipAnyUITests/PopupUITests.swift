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

        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout), "the popup's search field did not appear")
        XCTAssertTrue(harness.waitForRowCount(2), "expected the 2 seeded rows")

        harness.type("inv")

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

        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout), "the popup's search field did not appear")
        XCTAssertTrue(harness.waitForRowCount(3), "expected the 3 seeded rows")
        XCTAssertTrue(harness.row(containing: items[0]).isSelected, "item 1 is preselected")

        harness.typeKey(.downArrow, modifierFlags: [])
        harness.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(harness.row(containing: items[2]).isSelected, "↓ twice selects item 3")

        harness.typeKey(.return, modifierFlags: [])

        XCTAssertEqual(harness.waitForPasteboardString(items[2]), items[2], "↩ puts item 3 on the pasteboard")
        XCTAssertTrue(harness.searchField.waitForNonExistence(timeout: 5), "the popup closes after ↩")
    }

    /// The harness's retry path: a popup that isn't shown can be asked for again, and
    /// only the app launched by this test reacts.
    @MainActor
    func testOpenRequestShowsPopup() {
        let harness = UITestApp(seed: ["requested item"], openPopup: false)
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertFalse(harness.searchField.exists, "the popup isn't opened at launch here")

        harness.requestPopup(reason: "testing the request path")

        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout), "the request did not open the popup")
        XCTAssertTrue(harness.waitForRowCount(1))
    }

    /// F-50 AC3: with "Maximum visible rows" = 5 and 20 items, exactly 5 rows are
    /// visible when the popup opens; pressing ↓ moves past them and the list scrolls
    /// so the selection stays visible (item 8 after seven presses).
    @MainActor
    func testDownKeyScrollsToKeepSelectionVisible() {
        let token = UUID().uuidString.prefix(6)
        let items = (1 ... 20).map { "row \($0) \(token)" }
        let harness = UITestApp(seed: items, extraArguments: ["-maxVisibleRows", "<integer>5</integer>"])
        harness.launch()
        defer { harness.tearDown() }

        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout), "the popup's search field did not appear")
        XCTAssertTrue(harness.row(containing: items[0]).waitForExistence(timeout: UITestApp.appearanceTimeout), "the first row is listed")
        let list = harness.app.descendants(matching: .any)["historyList"]
        XCTAssertTrue(list.waitForExistence(timeout: UITestApp.appearanceTimeout), "the list is shown")
        XCTAssertEqual(Self.visibleTitles(harness, in: list, among: items), Array(items.prefix(5)), "exactly rows 1–5 are visible")

        for _ in 0 ..< 7 {
            harness.typeKey(.downArrow, modifierFlags: [])
        }

        let eighth = harness.row(containing: items[7])
        XCTAssertTrue(eighth.waitForExistence(timeout: 5), "row 8 exists")
        XCTAssertTrue(eighth.isSelected, "↓ seven times selects item 8")
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in Self.visibleTitles(harness, in: list, among: items).contains(items[7]) },
            object: nil
        )
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 5), .completed, "the list scrolled to keep item 8 visible")
        let visible = Self.visibleTitles(harness, in: list, among: items)
        XCTAssertEqual(visible.count, 5, "still five rows visible: \(visible)")
        XCTAssertFalse(visible.contains(items[0]), "item 1 scrolled out")
    }

    /// F-63 AC2: the preview's "Expire after…" menu works with a click although the preview
    /// never becomes key, and the metadata then says when the item expires.
    @MainActor
    func testExpireAfterMenuSetsExpiry() {
        let harness = UITestApp(seed: ["short-lived"], extraArguments: ["-previewDelayMs", "<integer>200</integer>"])
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.waitForRowCount(1))
        let menu = harness.app.menuButtons["previewExpiryMenu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the preview offers the menu")
        let expires = harness.app.staticTexts.matching(identifier: "previewMetadata")
            .matching(NSPredicate(format: "label == %@", "Expires")).firstMatch
        XCTAssertFalse(expires.exists, "no expiry yet")

        menu.click()
        harness.app.menuItems["1 hour"].click()
        XCTAssertTrue(expires.waitForExistence(timeout: 5), "the metadata shows the expiry")
        XCTAssertTrue(harness.searchField.exists, "the popup stays open")

        menu.click()
        harness.app.menuItems["Never"].click()
        XCTAssertTrue(expires.waitForNonExistence(timeout: 5), "Never removes it")
    }

    /// The seeded items whose rows lie entirely inside the list's frame.
    @MainActor
    private static func visibleTitles(_ harness: UITestApp, in list: XCUIElement, among items: [String]) -> [String] {
        let bounds = list.frame.insetBy(dx: 0, dy: -1)
        return items.filter { item in
            let row = harness.row(containing: item)
            return row.exists && !row.frame.isEmpty && bounds.contains(row.frame)
        }
    }
}

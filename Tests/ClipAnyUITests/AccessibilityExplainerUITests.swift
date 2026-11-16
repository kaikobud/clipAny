import XCTest

/// ADR-0014 end to end with `-ClipAnyFakeAccessibility untrusted` (a counting spy:
/// no real TCC prompt and no real key event can happen).
final class AccessibilityExplainerUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// F-22 AC2: ⌥↩ without permission copies the item and shows clipAny's sheet with
    /// "Grant access…"; nothing is prompted until that button is clicked.
    @MainActor
    func testPasteWithoutPermissionShowsSheet() {
        let item = "beta \(UUID().uuidString.prefix(8))"
        let harness = UITestApp(seed: [item], extraArguments: ["-ClipAnyFakeAccessibility", "untrusted"])
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout), "the popup did not open")
        XCTAssertTrue(harness.waitForRowCount(1))

        harness.typeKey(.return, modifierFlags: .option)

        let sheet = harness.app.windows["accessibilityExplainer"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "the explanation sheet did not appear")
        XCTAssertEqual(harness.waitForPasteboardString(item), item, "the item is copied anyway")
        let grant = sheet.buttons["grantAccessButton"]
        XCTAssertTrue(grant.exists)
        XCTAssertTrue(sheet.buttons["notNowButton"].exists)
        let prompts = sheet.descendants(matching: .any)["debugPromptCount"]
        XCTAssertEqual(prompts.value as? String, "0", "⌥↩ itself never prompts")

        grant.click()
        let onePrompt = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: prompts)
        XCTAssertEqual(XCTWaiter().wait(for: [onePrompt], timeout: 5), .completed, "\"Grant access…\" prompts exactly once")

        sheet.buttons["notNowButton"].click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }
}

import XCTest

/// The popup used with the keyboard alone (NFR-14): nothing here clicks, and keys go only
/// to an element that already has key focus. The global hotkey can't be pressed by
/// automation, so the popup is opened by the app (at launch) and by a request.
@MainActor
final class KeyboardOnlyUITests: XCTestCase {
    private let token = UUID().uuidString.prefix(6)

    // nonisolated: Swift 6.1 rejects sending the test case to XCTest's nonisolated
    // setUp from the main actor (T-116).
    override nonisolated func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    /// Search, move, preview, pin, delete, copy, clear, then Settings and back: every
    /// step with keys only.
    func testFullFlowWithoutMouse() {
        let items = ["apple \(token)", "banana \(token)", "cherry \(token)"]
        // The preview shortcut is ⌥Y here, as if recorded in Settings: a Mac with several
        // keyboard layouts may take ⌃Space (the default) for "previous input source".
        let previewShortcut = "<string>{\"carbonKeyCode\":16,\"carbonModifiers\":2048}</string>"
        let harness = UITestApp(
            seed: items,
            extraArguments: ["-previewAutoOpen", "<false/>", "-KeyboardShortcuts_togglePreview", previewShortcut]
        )
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.waitForRowCount(3))

        // Type to search; Esc clears the query and keeps the popup open (F-14, F-34).
        press(harness) { $0.typeText("ban") }
        XCTAssertTrue(harness.waitForRowCount(1))
        XCTAssertTrue(harness.row(containing: items[1]).isSelected)
        press(harness) { $0.typeKey(.escape, modifierFlags: []) }
        XCTAssertTrue(harness.waitForRowCount(3))

        // ↓ and ↑ move the selection (F-19).
        press(harness) { $0.typeKey(.downArrow, modifierFlags: []) }
        XCTAssertTrue(harness.row(containing: items[1]).isSelected)
        press(harness) { $0.typeKey(.upArrow, modifierFlags: []) }
        XCTAssertTrue(harness.row(containing: items[0]).isSelected)

        // The preview shortcut opens and closes the preview (F-31).
        let preview = harness.app.descendants(matching: .any)["previewText"]
        press(harness) { $0.typeKey("y", modifierFlags: .option) }
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "the shortcut opens the preview")
        press(harness) { $0.typeKey("y", modifierFlags: .option) }
        XCTAssertTrue(preview.waitForNonExistence(timeout: 5), "the shortcut closes the preview")

        // ⌥P pins, ⌥⌫ deletes (F-26, F-25).
        press(harness) { $0.typeKey("p", modifierFlags: .option) }
        XCTAssertTrue(harness.row(containing: "\(items[0]), Text, Pinned").waitForExistence(timeout: 5), "⌥P pins")
        press(harness) { $0.typeKey(.downArrow, modifierFlags: []) }
        XCTAssertTrue(harness.row(containing: items[1]).isSelected)
        press(harness) { $0.typeKey(.delete, modifierFlags: .option) }
        XCTAssertTrue(harness.waitForRowCount(2), "⌥⌫ deletes")
        XCTAssertFalse(harness.row(containing: items[1]).exists)

        // ↩ copies the selection and closes the popup (F-21).
        XCTAssertTrue(harness.row(containing: items[2]).isSelected)
        press(harness) { $0.typeKey(.return, modifierFlags: []) }
        XCTAssertEqual(harness.waitForPasteboardString(items[2]), items[2])
        XCTAssertTrue(harness.searchField.waitForNonExistence(timeout: 5), "↩ closes the popup")

        clearWithKeys(harness, keeping: "\(items[0]), Text, Pinned")
        openAndCloseSettingsWithKeys(harness)

        // Esc closes the popup (F-34).
        reopen(harness)
        press(harness) { $0.typeKey(.escape, modifierFlags: []) }
        XCTAssertTrue(harness.searchField.waitForNonExistence(timeout: 5), "Esc closes the popup")
    }

    /// ⌥⌘⌫ asks, ↩ confirms: the pin stays (F-43).
    private func clearWithKeys(_ harness: UITestApp, keeping pin: String) {
        reopen(harness)
        press(harness) { $0.typeKey(.delete, modifierFlags: [.option, .command]) }
        let alert = harness.app.dialogs.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "⌥⌘⌫ asks first")
        alert.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        reopen(harness)
        XCTAssertTrue(harness.waitForRowCount(1))
        XCTAssertTrue(harness.row(containing: pin).exists, "the pin survives clearing")
    }

    /// ⌘, opens Settings, focused, and ⌘W closes it (F-33). The popup is open.
    private func openAndCloseSettingsWithKeys(_ harness: UITestApp) {
        press(harness) { $0.typeKey(",", modifierFlags: .command) }
        XCTAssertTrue(harness.settingsWindow.waitForExistence(timeout: UITestApp.appearanceTimeout))
        XCTAssertTrue(harness.becomesForeground(within: 5), "Settings is active")
        harness.settingsWindow.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(harness.settingsWindow.waitForNonExistence(timeout: 5), "⌘W closes Settings")
    }

    /// Tab reaches the footer's buttons with the system's "Keyboard navigation" setting
    /// as it is, and Space presses the focused one; Esc or a letter is back in the search.
    func testTabReachesTheFooter() {
        let harness = UITestApp(
            seed: ["one \(token)"],
            extraArguments: ["-previewAutoOpen", "<false/>"]
        )
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.waitForRowCount(1))
        let settings = harness.app.buttons["footerSettings"]

        for _ in 0 ..< 6 where !hasFocus(settings) {
            harness.searchField.typeKey(.tab, modifierFlags: [])
        }
        XCTAssertTrue(hasFocus(settings), "Tab reaches the Settings button")
        settings.typeKey(.space, modifierFlags: [])
        XCTAssertTrue(harness.settingsWindow.waitForExistence(timeout: UITestApp.appearanceTimeout), "Space presses it")
    }

    /// Sends keys to the search field, which must have the focus already.
    private func press(_ harness: UITestApp, _ keys: (XCUIElement) -> Void) {
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: harness.searchField)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "the search field has key focus")
        keys(harness.searchField)
    }

    private func reopen(_ harness: UITestApp) {
        harness.requestPopup(reason: "stands for the global hotkey")
        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout), "the popup opens")
    }

    private func hasFocus(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) == true
    }
}

import XCTest

/// The Settings window, end to end (T-035).
final class SettingsUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// ⌘, in the popup opens Settings, focused (F-33 AC1); General shows the popup
    /// shortcut recorder, the three in-popup recorders and the paste toggles.
    @MainActor
    func testGeneralTabShowsShortcutRecorders() {
        let harness = UITestApp(seed: ["settings test"])
        harness.launch()
        defer { harness.tearDown() }

        XCTAssertTrue(harness.searchField.waitForExistence(timeout: 10), "the popup did not open")
        harness.app.typeKey(",", modifierFlags: .command)

        let window = harness.app.windows["settingsWindow"]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "⌘, did not open Settings")
        XCTAssertTrue(harness.app.wait(for: .runningForeground, timeout: 5), "Settings activates clipAny (F-33 AC1)")
        XCTAssertTrue(harness.searchField.waitForNonExistence(timeout: 5), "the popup closes when Settings opens")
        for name in ["togglePopup", "deleteItem", "pinItem", "togglePreview"] {
            let recorder = window.descendants(matching: .any)["shortcutRecorder.\(name)"]
            XCTAssertTrue(recorder.waitForExistence(timeout: 5), "missing recorder \(name)")
        }
        XCTAssertTrue(window.descendants(matching: .any)["autoPasteToggle"].exists)
        XCTAssertTrue(window.descendants(matching: .any)["alwaysPlainToggle"].exists)
    }
}

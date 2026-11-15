import XCTest

/// Checks that need a person, a signed build or real system permissions (ADR-0012 §9).
/// They run only in the **Manual** test plan and only when `CLIPANY_MANUAL=1` is set
/// in the scheme's test environment; everywhere else they skip with the steps to do
/// by hand. They are listed in the release checklist (T-089).
final class ManualUITests: XCTestCase {
    private func requireManualRun(_ steps: String) throws {
        guard ProcessInfo.processInfo.environment["CLIPANY_MANUAL"] == "1" else {
            throw XCTSkip("Manual check. Set CLIPANY_MANUAL=1 and run the Manual plan. Steps: \(steps)")
        }
    }

    /// F-54 AC1 (T-037), guided, on a signed build in /Applications. The tester opens
    /// Settings from the menu bar icon (right-click › Settings…) and turns on "Launch at
    /// login"; the test waits up to 2 minutes for the toggle to read on, so the
    /// registration needed no approval. Then, by hand: log out and in; clipAny is
    /// running and listed in System Settings › General › Login Items.
    @MainActor
    func testLaunchAtLoginRegistersOnSignedBuild() throws {
        try requireManualRun(
            "Install a signed build in /Applications; Settings › General › Launch at login on; log out and in; "
                + "clipAny runs and is listed in System Settings › General › Login Items."
        )
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        let toggle = app.windows["settingsWindow"].descendants(matching: .any)["launchAtLoginToggle"]
        let isOn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 1"), object: toggle)
        XCTAssertEqual(XCTWaiter().wait(for: [isOn], timeout: 120), .completed, "Launch at login did not turn on")
    }

    /// F-08 AC1 (T-038), guided: real global hotkeys can't be pressed by automation.
    /// The tester puts another app in full screen and presses ⇧⌘C within 2 minutes;
    /// the popup must appear over it.
    @MainActor
    func testHotkeyOverFullScreenAppOpensPopup() throws {
        try requireManualRun("Launch clipAny, make another app full screen, press ⇧⌘C: the popup opens over it.")
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.windows["popupPanel"].waitForExistence(timeout: 120), "⇧⌘C did not open the popup")
    }
}

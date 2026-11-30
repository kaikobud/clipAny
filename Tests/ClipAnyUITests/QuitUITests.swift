import XCTest

/// Every in-app quit finishes (T-117, D-1). The footer's Quit and Erase all data both
/// end in `NSApp.terminate` started from a main-actor task; before T-117 the app
/// waited forever for its own `applicationShouldTerminate` reply and hung.
final class QuitUITests: XCTestCase {
    /// How long a quit may take: the history is checkpointed first (ADR-0001).
    private static let quitTimeout: TimeInterval = 10

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// F-53: "Quit clipAny" in the popup footer quits the app.
    @MainActor
    func testFooterQuitTerminatesTheApp() {
        let harness = UITestApp(openPopup: true)
        harness.launch()
        defer { harness.tearDown() }

        let quit = harness.app.buttons["footerQuit"]
        XCTAssertTrue(quit.waitForExistence(timeout: UITestApp.appearanceTimeout), "the footer's Quit button isn't shown")
        quit.click()

        XCTAssertTrue(harness.app.wait(for: .notRunning, timeout: Self.quitTimeout), "the app did not terminate after the footer's Quit")
    }

    /// NFR-10: Erase all data ends by quitting (UI-test mode skips the relaunch and
    /// keeps the data in a temporary folder, so nothing of the user's is touched).
    @MainActor
    func testEraseAllDataTerminatesTheApp() {
        let harness = UITestApp(openPopup: false, openSettings: true)
        harness.launch()
        defer { harness.tearDown() }

        XCTAssertTrue(harness.ensureSettingsFront(), "the Settings window did not open")
        XCTAssertTrue(harness.selectSettingsTab("Advanced"), "the Advanced tab isn't selected")
        let erase = harness.settingsElement("eraseAllDataButton", in: "Advanced")
        XCTAssertNotNil(erase, "Advanced: missing eraseAllDataButton")
        erase?.click()

        let confirm = harness.app.buttons["confirmEraseButton"]
        XCTAssertTrue(confirm.waitForExistence(timeout: UITestApp.appearanceTimeout), "the erase confirmation isn't shown")
        confirm.click()

        XCTAssertTrue(harness.app.wait(for: .notRunning, timeout: Self.quitTimeout), "the app did not terminate after Erase all data")
    }
}

import AppKit
import XCTest

/// F-01 AC2 baseline, end to end: the launched app has no Dock icon, shows exactly
/// one status item, and its Quit menu item terminates it.
///
/// Since macOS 26 the system `MenuBarAgent` hosts every status item, so the items
/// no longer appear in the owning app's accessibility tree. On such hosts the
/// status-item assertions are skipped (with the reason) rather than passed; they
/// run on the macOS 14 CI runner. The Dock-icon assertion runs everywhere.
final class LaunchUITests: XCTestCase {
    /// The app's bundle identifier, derived from this runner's `$(APP_BUNDLE_ID).uitests`.
    private var appBundleIdentifier: String {
        let runnerID = Bundle(for: Self.self).bundleIdentifier ?? ""
        return runnerID.hasSuffix(".uitests") ? String(runnerID.dropLast(".uitests".count)) : runnerID
    }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testAppLaunchesWithoutDockIconAndOneStatusItem() throws {
        // UI-test mode: throwaway data, settings and pasteboard, no global hotkeys.
        let harness = UITestApp(openPopup: false)
        let app = harness.app
        app.launch()
        defer { harness.tearDown() }

        let running = NSRunningApplication.runningApplications(withBundleIdentifier: appBundleIdentifier)
        XCTAssertEqual(running.count, 1)
        XCTAssertEqual(running.first?.activationPolicy, .accessory, "an accessory app has no Dock icon")

        let statusItems = try ownStatusItems(of: app)
        XCTAssertEqual(statusItems.count, 1)
    }

    @MainActor
    func testQuitMenuItemTerminatesTheApp() throws {
        let harness = UITestApp(openPopup: false)
        let app = harness.app
        app.launch()
        defer { harness.tearDown() }

        // A left click opens the popup (F-13); the menu is on right-click (T-034).
        let statusItem = try ownStatusItems(of: app).firstMatch
        statusItem.rightClick()

        let quit = app.menuItems["quitMenuItem"]
        XCTAssertTrue(quit.waitForExistence(timeout: 5), "Quit menu item not found")
        quit.click()

        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "the app did not terminate")
    }

    /// The status items in the app's own accessibility tree. Skips the test when the
    /// OS hosts status items outside the app (MenuBarAgent, macOS 26+).
    @MainActor
    private func ownStatusItems(of app: XCUIApplication) throws -> XCUIElementQuery {
        let statusItems = app.descendants(matching: .statusItem)
        if statusItems.firstMatch.waitForExistence(timeout: 10) {
            return statusItems
        }
        let menuBarAgentHostsItems = !NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").isEmpty
        if menuBarAgentHostsItems {
            let version = ProcessInfo.processInfo.operatingSystemVersionString
            throw XCTSkip(
                "macOS \(version) hosts status items in MenuBarAgent, outside the app's accessibility tree. "
                    + "Checked on the macOS 14 CI runner (T-089) and in-process by AppLaunchTests."
            )
        }
        XCTFail("no status item appeared")
        return statusItems
    }
}

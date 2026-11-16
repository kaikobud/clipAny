import AppKit
import XCTest

/// Launches clipAny for a UI test with DEBUG-only options (ADR-0012 §9): a throwaway
/// data directory, settings suite and named pasteboard, so a test never touches the
/// user's history, preferences or clipboard.
@MainActor
struct UITestApp {
    let app = XCUIApplication()
    /// The pasteboard the app monitors and writes in this test.
    let pasteboard: NSPasteboard
    let dataDirectory: URL
    private let opensPopup: Bool
    private let opensSettings: Bool

    /// How long a window may take to appear after launch, or after a request. Generous:
    /// the gate runs while the Mac is in use and under build load.
    static let appearanceTimeout: TimeInterval = 15

    init(seed: [String] = [], openPopup: Bool = true, openSettings: Bool = false, extraArguments: [String] = []) {
        let token = UUID().uuidString
        pasteboard = NSPasteboard(name: NSPasteboard.Name("com.clipany.uitests.\(token)"))
        pasteboard.clearContents()
        dataDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("clipany-uitest-\(token)", isDirectory: true)
        app.launchEnvironment["CLIPANY_DATA_DIR"] = dataDirectory.path
        app.launchEnvironment["CLIPANY_PASTEBOARD_NAME"] = pasteboard.name.rawValue
        opensPopup = openPopup
        opensSettings = openSettings
        app.launchArguments += ["-ClipAnyUITestMode", "YES"]
        if !seed.isEmpty {
            app.launchArguments += ["-ClipAnyUITestSeed", seed.joined(separator: "|")]
        }
        if openPopup {
            app.launchArguments += ["-ClipAnyUITestOpenPopup", "YES"]
        }
        if openSettings {
            app.launchArguments += ["-ClipAnyUITestOpenSettings", "YES"]
        }
        app.launchArguments += extraArguments
    }

    /// Launches the app, then waits for the windows it was asked to open (once asking
    /// again, with a logged reason). The tests still assert that they appeared.
    func launch() {
        app.launch()
        if opensPopup {
            _ = waitForPopup()
        }
        if opensSettings {
            _ = waitForSettings()
        }
    }

    // MARK: Robustness while the Mac is in use

    /// Waits for the popup's search field. If it isn't there (someone using the Mac
    /// took the screen while the app started), asks the app once to open it again.
    @discardableResult
    func waitForPopup() -> Bool {
        if searchField.waitForExistence(timeout: Self.appearanceTimeout) {
            return true
        }
        requestPopup(reason: "the popup isn't shown \(Int(Self.appearanceTimeout)) s after launch")
        return searchField.waitForExistence(timeout: Self.appearanceTimeout)
    }

    /// The Settings window; asked for once more if it doesn't appear.
    @discardableResult
    func waitForSettings() -> Bool {
        let window = settingsWindow
        if window.waitForExistence(timeout: Self.appearanceTimeout) {
            return true
        }
        request("com.clipany.uitests.openSettings", reason: "Settings isn't shown \(Int(Self.appearanceTimeout)) s after launch")
        return window.waitForExistence(timeout: Self.appearanceTimeout)
    }

    var settingsWindow: XCUIElement {
        app.windows["settingsWindow"]
    }

    /// Makes sure clipAny is the active app with Settings shown before a test
    /// interacts with Settings.
    ///
    /// While another app holds activation, clipAny stays in the background: macOS 14+
    /// cooperative activation only lets an app activate itself when it handled the
    /// user's input, so neither `NSApp.activate()` from a request nor
    /// `XCUIApplication.activate()` brings it forward, and XCUITest's snapshot of a
    /// background accessory app usually has no Settings window. The popup, a
    /// non-activating panel at pop-up-menu level, stays reachable. So Settings is
    /// brought back the way a person would: the popup (asked for once, if it isn't
    /// shown) and a click on its Settings button, which is input to clipAny and so
    /// activates it (F-33). The click can only land on the popup, which floats above
    /// other apps' windows. Logged as an activity.
    @discardableResult
    func ensureSettingsFront() -> Bool {
        if app.state == .runningForeground, settingsWindow.exists {
            return true
        }
        XCTContext
            .runActivity(
                named: "clipAny isn't active with Settings shown (app state \(app.state.rawValue)); reopening Settings from the popup"
            ) { _ in
                if !searchField.exists {
                    requestPopup(reason: "the popup is needed to bring Settings back")
                }
                let settingsButton = app.buttons["footerSettings"]
                guard settingsButton.waitForExistence(timeout: Self.appearanceTimeout) else { return }
                settingsButton.click()
            }
        return becomesForeground(within: Self.appearanceTimeout) && settingsWindow.waitForExistence(timeout: Self.appearanceTimeout)
    }

    /// An element of the Settings window, re-establishing Settings first if clipAny
    /// lost activation in the meantime. `nil` if it doesn't appear.
    func settingsElement(_ identifier: String) -> XCUIElement? {
        let element = settingsWindow.descendants(matching: .any)[identifier].firstMatch
        if element.waitForExistence(timeout: 2) {
            return element
        }
        ensureSettingsFront()
        return element.waitForExistence(timeout: Self.appearanceTimeout) ? element : nil
    }

    /// Whether clipAny is the active app with Settings shown, at some moment within
    /// `timeout`, sampled every 50 ms right after the request that should do both
    /// (F-33 AC1). Another app taking activation back afterwards doesn't hide it.
    func showsSettingsInForeground(within timeout: TimeInterval) -> Bool {
        waitUntil(timeout: timeout, interval: 0.05) { app.state == .runningForeground && settingsWindow.exists }
    }

    /// Whether clipAny becomes the active app within `timeout`, sampled every 50 ms
    /// (XCUITest's own state wait samples about once a second, so another app taking
    /// activation back within that second would hide a real activation).
    func becomesForeground(within timeout: TimeInterval) -> Bool {
        waitUntil(timeout: timeout, interval: 0.05) { app.state == .runningForeground }
    }

    private func waitUntil(timeout: TimeInterval, interval: TimeInterval = 0.25, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(interval))
        }
        return true
    }

    /// Asks the running app to open the popup (the harness's one retry uses it).
    func requestPopup(reason: String) {
        request("com.clipany.uitests.openPopup", reason: reason)
    }

    /// Posts a UI-test request (`UITestRequests` in the app), addressed by this test's
    /// pasteboard name so only this app instance reacts, and logs why.
    private func request(_ name: String, reason: String) {
        XCTContext.runActivity(named: "Asking the app again: \(reason)") { _ in
            DistributedNotificationCenter.default().postNotificationName(
                NSNotification.Name(name),
                object: pasteboard.name.rawValue,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    /// Types into the popup. If key focus moved to another app (someone using the
    /// Mac), the search field is clicked first so the keys reach the popup, never
    /// another app.
    func type(_ text: String) {
        focusSearchField()
        searchField.typeText(text)
    }

    func typeKey(_ key: XCUIKeyboardKey, modifierFlags: XCUIElement.KeyModifierFlags = []) {
        focusSearchField()
        searchField.typeKey(key, modifierFlags: modifierFlags)
    }

    func typeKey(_ key: String, modifierFlags: XCUIElement.KeyModifierFlags) {
        focusSearchField()
        searchField.typeKey(key, modifierFlags: modifierFlags)
    }

    private func focusSearchField() {
        guard searchField.exists, (searchField.value(forKey: "hasKeyboardFocus") as? Bool) != true else { return }
        XCTContext.runActivity(named: "The search field lost keyboard focus; clicking it") { _ in
            searchField.click()
        }
    }

    func tearDown() {
        app.terminate()
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: dataDirectory)
    }

    // MARK: Popup

    /// Keys are sent to this element rather than to the app: XCTest computes the
    /// target's display from its frame, and an app whose only windows are the popup
    /// and status-bar windows has a degenerate frame on macOS 26+ (the runner aborted
    /// in `SLSGetDisplaysWithRect`).
    var searchField: XCUIElement {
        app.searchFields["popupSearchField"]
    }

    var rows: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "historyRow")
    }

    func row(containing text: String) -> XCUIElement {
        rows.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    var popup: XCUIElement {
        app.windows["popupPanel"]
    }

    /// Waits until `count` rows are listed.
    func waitForRowCount(_ count: Int, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate { _, _ in rows.count == count }
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The plain text on the test pasteboard, waiting up to `timeout` for `expected`.
    func waitForPasteboardString(_ expected: String, timeout: TimeInterval = 5) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        var current = pasteboard.string(forType: .string)
        while current != expected, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            current = pasteboard.string(forType: .string)
        }
        return current
    }
}

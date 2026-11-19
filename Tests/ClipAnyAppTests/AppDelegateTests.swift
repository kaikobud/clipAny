import AppKit
import ClipSettings
import Testing
@testable import ClipAnyApp

/// The application delegate's reopen path (F-46).
@MainActor
@Suite(.serialized)
struct AppDelegateTests {
    /// F-46 AC2: with the menu bar icon hidden, opening clipAny again (Finder, the
    /// Dock, `open`) shows Settings. A delegate over the test environment, so the
    /// host app's own windows are untouched.
    @Test func testReopenOpensSettings() async {
        let harness = EnvironmentHarness()
        await harness.start()
        harness.environment.settings.showMenuBarIcon = false
        await harness.waitUntil { harness.environment.statusItem?.isShown == false }
        #expect(harness.environment.statusItem?.isShown == false)
        #expect(!harness.environment.settingsWindow.isVisible)
        let delegate = AppDelegate()
        delegate.environment = harness.environment

        let handled = delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)

        #expect(!handled, "the delegate handled it; AppKit does nothing more")
        #expect(harness.environment.settingsWindow.isVisible)
        harness.environment.settingsWindow.close()
        await harness.tearDown()
    }
}

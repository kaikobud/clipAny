import ClipShared
import ClipTestSupport
import Testing
@testable import ClipSettingsUI

/// Settings › General › Updates (F-55) over a spy updater.
@MainActor
struct UpdateSettingsModelTests {
    /// "Check for updates automatically" shows the updater's value and writes the
    /// updater's own `automaticallyChecksForUpdates`, both ways; it never starts a check.
    @Test func testAutoCheckToggleBindsToUpdater() {
        let updater = SpyUpdater(automaticallyChecksForUpdates: true)
        let model = UpdateSettingsModel(updater: updater)
        #expect(model.automaticallyChecksForUpdates)

        model.automaticallyChecksForUpdates = false
        #expect(!updater.automaticallyChecksForUpdates)
        #expect(!model.automaticallyChecksForUpdates)
        model.automaticallyChecksForUpdates = true
        #expect(updater.automaticChecksWrites == [false, true])
        #expect(updater.checkCount == 0, "the toggle never checks")

        // A change made elsewhere (Sparkle's own dialog) shows after a refresh.
        updater.automaticallyChecksForUpdates = false
        model.refresh()
        #expect(!model.automaticallyChecksForUpdates)
    }

    /// F-55 AC1 path: "Check now" asks the updater for one check, and is offered only
    /// while the updater can check.
    @Test func testCheckNowCallsUpdater() {
        let updater = SpyUpdater(automaticallyChecksForUpdates: false)
        let model = UpdateSettingsModel(updater: updater)
        #expect(model.canCheckForUpdates)
        model.checkNow()
        #expect(updater.checkCount == 1)
        #expect(!updater.automaticallyChecksForUpdates, "Check now leaves the automatic setting alone")

        updater.canCheckForUpdates = false
        model.refresh()
        #expect(!model.canCheckForUpdates)

        // The inert stand-in of tests and test modes can never check.
        let inert = UpdateSettingsModel(updater: SpyUpdater(canCheckForUpdates: false))
        #expect(!inert.canCheckForUpdates)
    }
}

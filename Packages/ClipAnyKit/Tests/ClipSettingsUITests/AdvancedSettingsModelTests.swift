import ClipSettings
import Foundation
import Testing
@testable import ClipSettingsUI

@MainActor
struct AdvancedSettingsModelTests {
    private let settings = TestSettings()
    private let maintenance = SpyMaintenance()

    /// F-41: the toggle and the menu bar ⌥-click change the same setting.
    @Test func testPauseMirrorsMenuBar() {
        let model = AdvancedSettingsModel(settings: settings.store, maintenance: maintenance)
        #expect(!model.paused)
        settings.store.paused = true // what the ⌥-click does
        #expect(model.paused)
        model.paused = false
        #expect(!settings.store.paused)
    }

    /// F-01: 100…2,000 ms.
    @Test func testCheckIntervalClamped() {
        let model = AdvancedSettingsModel(settings: settings.store, maintenance: maintenance)
        #expect(model.checkIntervalMs == 500)
        model.checkIntervalMs = 50
        #expect(model.checkIntervalMs == 100)
        model.checkIntervalMs = 5000
        #expect(model.checkIntervalMs == 2000)
        #expect(settings.store.captureRules.checkInterval == .milliseconds(2000))
        #expect(model.checkIntervalRange == 100 ... 2000)
    }

    /// F-43: on by default, and switchable.
    @Test func testConfirmBeforeClearingDefaultOn() {
        let model = AdvancedSettingsModel(settings: settings.store, maintenance: maintenance)
        #expect(model.confirmBeforeClearing)
        model.confirmBeforeClearing = false
        #expect(!settings.store.confirmBeforeClearing)
    }

    /// NFR-10: Erase All Data asks first; Cancel does nothing, Erase runs it once.
    @Test func testEraseAllDataAsksThenRuns() async {
        let model = AdvancedSettingsModel(settings: settings.store, maintenance: maintenance)
        model.requestErase()
        #expect(model.isConfirmingErase)
        model.cancelErase()
        #expect(!model.isConfirmingErase)
        #expect(maintenance.eraseCount == 0)

        model.requestErase()
        await model.confirmErase()
        #expect(!model.isConfirmingErase)
        #expect(!model.isErasing)
        #expect(maintenance.eraseCount == 1)
        #expect(model.eraseFailure == nil)
    }

    /// Architecture §6: a failed erase shows the reason and the recovery suggestion inline.
    @Test func testEraseFailureShowsReasonAndSuggestion() async {
        struct Failure: LocalizedError {
            var errorDescription: String? {
                "It failed."
            }

            var recoverySuggestion: String? {
                "Try again."
            }
        }
        maintenance.eraseError = Failure()
        let model = AdvancedSettingsModel(settings: settings.store, maintenance: maintenance)
        model.requestErase()
        await model.confirmErase()
        #expect(model.eraseFailure == "It failed. Try again.")
        // Asking again clears the old message.
        model.requestErase()
        #expect(model.eraseFailure == nil)
    }

    /// F-44, F-45: both toggles are off by default and write the settings the app reads.
    @Test func testClearOnQuitAndClearClipboardToggles() {
        let settings = TestSettings()
        let model = AdvancedSettingsModel(settings: settings.store, maintenance: SpyMaintenance())
        #expect(!model.clearOnQuit)
        #expect(!model.clearSystemClipboardOnClear)
        model.clearOnQuit = true
        model.clearSystemClipboardOnClear = true
        #expect(settings.store.clearOnQuit)
        #expect(settings.store.clearSystemClipboardOnClear)
    }
}

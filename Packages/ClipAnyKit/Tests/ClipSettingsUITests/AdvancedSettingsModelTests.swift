import ClipSettings
import Testing
@testable import ClipSettingsUI

@MainActor
struct AdvancedSettingsModelTests {
    private let settings = TestSettings()

    /// F-41: the toggle and the menu bar ⌥-click change the same setting.
    @Test func testPauseMirrorsMenuBar() {
        let model = AdvancedSettingsModel(settings: settings.store)
        #expect(!model.paused)
        settings.store.paused = true // what the ⌥-click does
        #expect(model.paused)
        model.paused = false
        #expect(!settings.store.paused)
    }

    /// F-01: 100…2,000 ms.
    @Test func testCheckIntervalClamped() {
        let model = AdvancedSettingsModel(settings: settings.store)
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
        let model = AdvancedSettingsModel(settings: settings.store)
        #expect(model.confirmBeforeClearing)
        model.confirmBeforeClearing = false
        #expect(!settings.store.confirmBeforeClearing)
    }
}

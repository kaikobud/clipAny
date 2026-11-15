import ClipHotkeys
import ClipSettings
import ClipShared
import ClipTestSupport
import KeyboardShortcuts
import Testing
@testable import ClipSettingsUI

@MainActor
struct GeneralSettingsModelTests {
    private let settings = TestSettings()
    private let accessibility = SpyAccessibilityPermission(trusted: true)
    private let conflicts = FakeConflictChecker()

    private func model(stored: [HotkeyName: KeyboardShortcuts.Shortcut] = [:]) -> GeneralSettingsModel {
        GeneralSettingsModel(settings: settings.store, accessibility: accessibility, conflicts: conflicts) { stored[$0] }
    }

    @Test func testAutoPasteToggleWritesSetting() {
        let model = model()
        #expect(!model.autoPaste)
        model.autoPaste = true
        #expect(settings.store.autoPaste)
        model.autoPaste = false
        #expect(!settings.store.autoPaste)
    }

    @Test func testAlwaysPlainToggleWritesSetting() {
        let model = model()
        #expect(!model.alwaysPastePlain)
        model.alwaysPastePlain = true
        #expect(settings.store.alwaysPastePlain)
        settings.store.alwaysPastePlain = false
        #expect(!model.alwaysPastePlain)
    }

    /// F-08 AC4: a shortcut that clashes with a system shortcut shows a warning naming it.
    @Test func testConflictMessageShownForConflictingShortcut() {
        let spotlight = KeyboardShortcuts.Shortcut(.space, modifiers: [.command])
        conflicts.conflictsByShortcut[spotlight] = [
            ShortcutConflict(kind: .system, localizedName: "Spotlight: Show Spotlight search"),
        ]
        let model = model()
        model.shortcutDidChange(.togglePopup, to: spotlight)
        #expect(model.popupShortcutWarnings.count == 1)
        #expect(model.popupShortcutWarnings.first?.contains("Spotlight: Show Spotlight search") == true)

        // A shortcut without conflicts clears the warning; so does clearing the recorder.
        model.shortcutDidChange(.togglePopup, to: KeyboardShortcuts.Shortcut(.v, modifiers: [.control, .option]))
        #expect(model.popupShortcutWarnings.isEmpty)
        model.shortcutDidChange(.togglePopup, to: spotlight)
        model.shortcutDidChange(.togglePopup, to: nil)
        #expect(model.popupShortcutWarnings.isEmpty)
    }

    @Test func testRefreshChecksTheStoredPopupShortcut() {
        let stored = KeyboardShortcuts.Shortcut(.c, modifiers: [.command, .shift])
        conflicts.conflictsByShortcut[stored] = [ShortcutConflict(kind: .registrationFailed, localizedName: "another app")]
        let model = model(stored: [.togglePopup: stored])
        model.refresh()
        #expect(conflicts.checked == [stored])
        #expect(model.popupShortcutWarnings.count == 1)
    }

    /// A cleared local recorder means "the default" (`LocalBindings.current`), and says so.
    @Test func testClearedLocalShortcutShowsDefaultHint() {
        let model = model(stored: [.pinItem: KeyboardShortcuts.Shortcut(.k, modifiers: [.option])])
        #expect(model.defaultHint(for: .deleteItem)?.contains("⌫") == true)
        #expect(model.defaultHint(for: .pinItem) == nil)
        #expect(model.defaultHint(for: .togglePopup) == nil)
    }
}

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
    private let loginItem = FakeLoginItemController()

    private func model(stored: [HotkeyName: KeyboardShortcuts.Shortcut] = [:]) -> GeneralSettingsModel {
        GeneralSettingsModel(settings: settings.store, accessibility: accessibility, conflicts: conflicts, loginItem: loginItem) {
            stored[$0]
        }
    }

    /// F-59: "Notify on copy and select" (default off) writes the setting the app's
    /// notification service follows, and the button opens System Settings ›
    /// Notifications through the injected action (never for real in tests).
    @Test func testNotificationsToggleWritesSetting() {
        var opened = 0
        let model = GeneralSettingsModel(
            settings: settings.store,
            accessibility: accessibility,
            conflicts: conflicts,
            loginItem: loginItem,
            currentShortcut: { _ in nil },
            openNotificationSettings: { opened += 1 }
        )
        #expect(!model.notificationsEnabled)
        model.notificationsEnabled = true
        #expect(settings.store.notificationsEnabled)
        model.notificationsEnabled = false
        #expect(!settings.store.notificationsEnabled)
        model.openNotificationSettings()
        #expect(opened == 1)
    }

    /// F-15: the Search mode menu (default Exact) writes the setting.
    @Test func testSearchModeMenuWritesSetting() {
        let model = model()
        #expect(model.searchMode == .exact)
        model.searchMode = .mixed
        #expect(settings.store.searchMode == .mixed)
        let titles = SearchModeSetting.allCases.map(GeneralSettingsModel.title(of:))
        #expect(titles == ["Exact", "Fuzzy", "Regular expression", "Mixed"])
    }

    /// F-09: "Cycle through history" (default on) writes the setting cycling reads.
    @Test func testHistoryCyclingToggleWritesSetting() {
        let model = model()
        #expect(model.historyCycling)
        model.historyCycling = false
        #expect(!settings.store.historyCycling)
        model.historyCycling = true
        #expect(settings.store.historyCycling)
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

    /// F-10 (T-098): the empty "Paste previous item" recorder suggests ⌥⇧⌘V; once a
    /// shortcut is recorded the hint goes. Nothing is assigned by default (AC2).
    @Test func testPastePreviousHintSuggestsOptionShiftCommandV() {
        let empty = model()
        let hint = empty.defaultHint(for: .pastePrevious)
        #expect(hint?.hasPrefix("Suggested: ") == true)
        #expect(hint?.contains("⌥⇧⌘") == true)

        let recorded = model(stored: [.pastePrevious: KeyboardShortcuts.Shortcut(.p, modifiers: [.control, .option])])
        #expect(recorded.defaultHint(for: .pastePrevious) == nil)
    }

    /// F-54: the toggle drives the login item; opening Settings never registers it.
    @Test func testLaunchAtLoginToggleUsesLoginItem() {
        let model = model()
        model.refresh()
        #expect(!model.launchAtLogin)
        #expect(loginItem.setEnabledCalls.isEmpty, "default off: never registered automatically")
        #expect(loginItem.refreshCount == 1)

        model.launchAtLogin = true
        #expect(loginItem.setEnabledCalls == [true])
        #expect(model.launchAtLogin)
        model.launchAtLogin = false
        #expect(loginItem.setEnabledCalls == [true, false])
        #expect(!model.launchAtLogin)

        loginItem.failsNextChange = true
        model.launchAtLogin = true
        #expect(model.loginItemError != nil)
        #expect(!model.launchAtLogin)
    }

    /// ADR-0008: a registration awaiting approval offers "Open Login Items".
    @Test func testRequiresApprovalOffersLoginItems() {
        loginItem.statusAfterEnabling = .requiresApproval
        let model = model()
        model.launchAtLogin = true
        #expect(model.loginItemNeedsApproval)
        #expect(!model.launchAtLogin)
        model.openLoginItems()
        #expect(loginItem.openSettingsCount == 1)
    }

    /// F-24 AC3 (ADR-0014 (a)): turning it on untrusted explains and prompts once.
    @Test func testEnablingAutoPasteUntrustedExplainsAndPromptsOnce() {
        let untrusted = SpyAccessibilityPermission(trusted: false)
        let model = GeneralSettingsModel(settings: settings.store, accessibility: untrusted, conflicts: conflicts, loginItem: loginItem)
        model.autoPaste = true
        #expect(settings.store.autoPaste, "the toggle stays on")
        #expect(model.showsAutoPasteExplanation)
        #expect(untrusted.promptRequests == [.userEnabledAutoPaste])
        // Setting it on again doesn't prompt again; turning it off hides the explanation.
        model.autoPaste = true
        #expect(untrusted.promptRequests.count == 1)
        model.autoPaste = false
        #expect(!model.showsAutoPasteExplanation)
        #expect(untrusted.promptRequests.count == 1)
    }

    @Test func testEnablingAutoPasteTrustedNeverPrompts() {
        let model = model()
        model.autoPaste = true
        #expect(!model.showsAutoPasteExplanation)
        #expect(accessibility.promptRequests.isEmpty)
    }
}

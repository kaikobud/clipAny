import AppKit
import ClipSettings
import ClipShared
import Foundation
import Testing
@testable import ClipMenuBar

/// Records what the status item asks for.
@MainActor
private final class SpyStatusActions: StatusItemActions {
    var primaryAnchors: [CGRect] = []
    var optionClicks = 0
    var optionShiftClicks = 0
    var settingsCount = 0
    var quitCount = 0
    /// The coordinator's ⌥-click behaviour: toggle the paused setting.
    var settings: SettingsStore?

    func statusItemPrimaryClick(anchor: CGRect) {
        primaryAnchors.append(anchor)
    }

    func statusItemOptionClick() {
        optionClicks += 1
        settings?.paused.toggle()
    }

    func statusItemOptionShiftClick() {
        optionShiftClicks += 1
    }

    var clearRequests: [ClearScope] = []

    func clearHistory(_ scope: ClearScope) async {
        clearRequests.append(scope)
    }

    func openSettings() {
        settingsCount += 1
    }

    func quit() {
        quitCount += 1
    }
}

/// A controller on a private status bar (not the real menu bar) and throwaway settings.
@MainActor
private final class Harness {
    let suiteName = "test-\(UUID().uuidString)"
    let settings: SettingsStore
    let actions = SpyStatusActions()
    let statusBar = NSStatusBar()
    let controller: StatusItemController

    init() {
        settings = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
        actions.settings = settings
        controller = StatusItemController(settings: settings, actions: actions, statusBar: statusBar, productName: "clipAny")
    }

    deinit {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    /// Lets the observation re-registration run.
    func settle() async {
        for _ in 0 ..< 10 {
            await Task.yield()
        }
    }
}

@MainActor
@Suite(.serialized)
struct StatusItemControllerTests {
    @Test func testCreatesExactlyOneStatusItem() throws {
        let harness = Harness()
        defer { harness.controller.remove() }
        let item = try #require(harness.controller.statusItem)
        #expect(item.button != nil)
        #expect(item.button?.identifier == StatusItemController.Identifier.button)
        #expect(item.button?.accessibilityLabel() == "clipAny")
        // One item per controller: the menu is not attached (a left click must not open it).
        #expect(item.menu == nil)
        harness.controller.remove()
        #expect(harness.controller.statusItem == nil)
    }

    @Test func testPrimaryClickOpensPopupWithAnchor() {
        let harness = Harness()
        defer { harness.controller.remove() }
        harness.controller.handleClick(modifiers: [], isRightClick: false)
        #expect(harness.actions.primaryAnchors.count == 1)
        #expect(harness.actions.optionClicks == 0)
        #expect(harness.actions.primaryAnchors.first == (harness.controller.anchorFrame ?? .zero))
        // Caps Lock doesn't change the meaning of a click.
        harness.controller.handleClick(modifiers: [.capsLock], isRightClick: false)
        #expect(harness.actions.primaryAnchors.count == 2)
    }

    @Test func testOptionClickTogglesPauseAndDimsIcon() async {
        let harness = Harness()
        defer { harness.controller.remove() }
        #expect(!harness.controller.isShownPaused)

        harness.controller.handleClick(modifiers: [.option], isRightClick: false)
        await harness.settle()
        #expect(harness.actions.optionClicks == 1)
        #expect(harness.settings.paused)
        #expect(harness.controller.isShownPaused)
        #expect(harness.controller.statusItem?.button?.accessibilityValue() is String)

        harness.controller.handleClick(modifiers: [.option], isRightClick: false)
        await harness.settle()
        #expect(!harness.settings.paused)
        #expect(!harness.controller.isShownPaused)

        // ⌥⇧-click is "ignore next copy", not pause (F-41 AC2).
        harness.controller.handleClick(modifiers: [.option, .shift], isRightClick: false)
        #expect(harness.actions.optionShiftClicks == 1)
        #expect(harness.actions.optionClicks == 2)
        #expect(harness.actions.primaryAnchors.isEmpty)
    }

    /// F-41 AC2: ⌥⇧-click asks for "ignore next copy" once per click; it neither
    /// pauses recording nor opens the popup or the menu.
    @Test func testOptionShiftClickIgnoresNext() async {
        let harness = Harness()
        defer { harness.controller.remove() }

        harness.controller.handleClick(modifiers: [.option, .shift], isRightClick: false)
        await harness.settle()
        #expect(harness.actions.optionShiftClicks == 1)
        #expect(harness.actions.optionClicks == 0)
        #expect(harness.actions.primaryAnchors.isEmpty)
        #expect(!harness.settings.paused)
        #expect(!harness.controller.isShownPaused)

        // Caps Lock doesn't change it; each click asks again.
        harness.controller.handleClick(modifiers: [.option, .shift, .capsLock], isRightClick: false)
        #expect(harness.actions.optionShiftClicks == 2)
        #expect(harness.controller.statusItem?.menu == nil)
    }

    @Test func testPausedSettingFromElsewhereDimsIcon() async {
        let harness = Harness()
        defer { harness.controller.remove() }
        harness.settings.paused = true
        await harness.settle()
        #expect(harness.controller.isShownPaused)
    }

    @Test func testIconIsTemplate() throws {
        let harness = Harness()
        defer { harness.controller.remove() }
        let image = try #require(harness.controller.statusItem?.button?.image)
        #expect(image.isTemplate)
        for style in MenuBarIconStyle.allCases {
            let styled = try #require(style.templateImage(accessibilityDescription: "clipAny"))
            #expect(styled.isTemplate, "\(style) must be a template image")
        }
    }

    @Test func testMenuHasSettingsAndQuit() throws {
        let harness = Harness()
        defer { harness.controller.remove() }
        let items = harness.controller.menu.items.filter { !$0.isSeparatorItem }
        #expect(items.map(\.identifier) == [
            StatusItemController.Identifier.clearMenuItem,
            StatusItemController.Identifier.clearAllMenuItem,
            StatusItemController.Identifier.settingsMenuItem,
            StatusItemController.Identifier.quitMenuItem,
        ])
        let quit = try #require(items.last)
        #expect(quit.keyEquivalent == "q")
        #expect(quit.title.contains("clipAny"))
        _ = quit.target.map { target in (target as AnyObject).perform(quit.action, with: quit) }
        #expect(harness.actions.quitCount == 1)
        let settingsItem = try #require(items.first { $0.identifier == StatusItemController.Identifier.settingsMenuItem })
        _ = settingsItem.target.map { target in (target as AnyObject).perform(settingsItem.action, with: settingsItem) }
        #expect(harness.actions.settingsCount == 1)
    }

    /// F-43: "Clear History" (⌥⌘⌫) and "Clear All History" (⇧⌥⌘⌫) ask the app to clear.
    @Test func testMenuClearItemsRequestClear() async throws {
        let harness = Harness()
        defer { harness.controller.remove() }
        let menu = harness.controller.menu
        let clear = try #require(menu.items.first { $0.identifier == StatusItemController.Identifier.clearMenuItem })
        let clearAll = try #require(menu.items.first { $0.identifier == StatusItemController.Identifier.clearAllMenuItem })
        #expect(clear.keyEquivalent == "\u{8}")
        #expect(clear.keyEquivalentModifierMask == [.command, .option])
        #expect(clearAll.keyEquivalent == "\u{8}")
        #expect(clearAll.keyEquivalentModifierMask == [.command, .option, .shift])
        #expect(!clear.title.isEmpty && !clearAll.title.isEmpty)

        menu.performActionForItem(at: menu.index(of: clear))
        menu.performActionForItem(at: menu.index(of: clearAll))
        for _ in 0 ..< 100 where harness.actions.clearRequests.count < 2 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(harness.actions.clearRequests == [.unpinned, .all])
    }

    /// F-46 AC1: unchecking "Show menu bar icon" removes the item from the menu bar
    /// (no frame, so "Menu bar icon" placement falls back to the cursor, EC-15);
    /// checking it shows it again. The controller keeps working meanwhile; the global
    /// hotkey is registered elsewhere and is untouched (the composed app's
    /// `AppEnvironmentTests.testHiddenMenuBarIconHotkeyStillOpensPopup` presses it).
    @Test func testHideRemovesStatusItemHotkeyStillWorks() async {
        let harness = Harness()
        defer { harness.controller.remove() }
        #expect(harness.settings.showMenuBarIcon, "shown by default")
        #expect(harness.controller.isShown)

        harness.settings.showMenuBarIcon = false
        await harness.settle()

        #expect(!harness.controller.isShown)
        #expect(harness.controller.statusItem?.isVisible == false)
        #expect(harness.controller.anchorFrame == nil)
        // The actions still route (e.g. Settings from the reopen path, F-46 AC2).
        harness.controller.handleClick(modifiers: [.option], isRightClick: false)
        #expect(harness.actions.optionClicks == 1)

        harness.settings.showMenuBarIcon = true
        await harness.settle()
        #expect(harness.controller.isShown)
    }

    /// F-47 AC1: choosing another style swaps the item's image on the next main-actor
    /// turn after the change, without a relaunch; it is still a template image.
    @Test func testStyleChangeAppliesWithoutRelaunch() async throws {
        let harness = Harness()
        defer { harness.controller.remove() }
        #expect(harness.controller.shownIconStyle == .clipAny)
        let before = try #require(harness.controller.statusItem?.button?.image?.tiffRepresentation)

        harness.settings.menuBarIconStyle = .paperclip
        await harness.settle()

        #expect(harness.controller.shownIconStyle == .paperclip)
        let image = try #require(harness.controller.statusItem?.button?.image)
        #expect(image.isTemplate)
        #expect(image.tiffRepresentation != before)
        for style in MenuBarIconStyle.allCases {
            harness.settings.menuBarIconStyle = style
            await harness.settle()
            #expect(harness.controller.shownIconStyle == style)
            #expect(harness.controller.statusItem?.button?.image?.isTemplate == true)
        }
    }
}

import AppKit
import Carbon.HIToolbox
import ClipMenuBar
import ClipPopupUI
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// The clear flows through the real composition root (T-040, F-43, F-30): the popup's
/// chords, its footer and the status menu → confirmation → scrubbing clear → search
/// resync → the popup closes. The confirmation is answered by the harness (no alert).
@MainActor
@Suite(.serialized)
struct ClearHistoryTests {
    /// F-43 AC1, F-30 AC1: 3 pins and 50 unpinned items; ⌥⌘⌫ and confirm → only the
    /// 3 pins remain, in the list and in search.
    @Test func testClearUnpinnedWithConfirmationKeepsPins() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        try await fill(harness, pins: 3, unpinned: 50)
        await harness.openPopup()

        #expect(pressClearChord(harness, all: false))
        await harness.waitUntil { harness.environment.viewModel.rows.count == 3 }

        #expect(harness.clearConfirmations == [.unpinned])
        let rows = harness.environment.viewModel.rows
        #expect(rows.count == 3)
        let allPinned = rows.allSatisfy(\.isPinned)
        #expect(allPinned)
        #expect(try await harness.environment.history.summaries(sort: .lastCopied).count == 3)
        #expect(await searchCount(harness, "item") == 0)
        #expect(await searchCount(harness, "pin") == 3)
        await harness.tearDown()
    }

    /// F-43 AC2: ⇧⌥⌘⌫ and confirm → 0 items, pins included; search is empty too.
    @Test func testClearAllRemovesPins() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        try await fill(harness, pins: 3, unpinned: 10)
        await harness.openPopup()

        #expect(pressClearChord(harness, all: true))
        await harness.waitUntil { harness.environment.viewModel.rows.isEmpty }

        #expect(harness.clearConfirmations == [.all])
        #expect(harness.environment.viewModel.rows.isEmpty)
        #expect(try await harness.environment.history.summaries(sort: .lastCopied).isEmpty)
        #expect(await searchCount(harness, "") == 0)
        await harness.tearDown()
    }

    /// F-43 AC3: with "Confirm before clearing" off there is no confirmation; with it
    /// on and declined, nothing is cleared.
    @Test func testNoDialogWhenConfirmOff() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        try await fill(harness, pins: 1, unpinned: 5)

        harness.confirmsClear = false
        await harness.environment.popupCoordinator.clearHistory(.unpinned)
        #expect(harness.clearConfirmations == [.unpinned])
        #expect(try await harness.environment.history.summaries(sort: .lastCopied).count == 6)

        harness.environment.settings.confirmBeforeClearing = false
        await harness.environment.popupCoordinator.clearHistory(.unpinned)
        #expect(harness.clearConfirmations == [.unpinned], "no confirmation when the setting is off")
        #expect(try await harness.environment.history.summaries(sort: .lastCopied).count == 1)
        #expect(await searchCount(harness, "item") == 0)
        await harness.tearDown()
    }

    /// F-45 AC1: with "Clear system clipboard when clearing history" on, clearing
    /// empties the pasteboard; with it off (the default) the pasteboard is untouched.
    @Test func testClearsSystemPasteboardWhenEnabled() async {
        let harness = EnvironmentHarness()
        await harness.start()
        harness.environment.settings.confirmBeforeClearing = false
        await harness.copy("on the clipboard")
        #expect(!harness.environment.settings.clearSystemClipboardOnClear)

        await harness.environment.popupCoordinator.clearHistory(.unpinned)
        #expect(harness.pasteboard.clearCount == 0, "off: the pasteboard is untouched")
        #expect(harness.pasteboard.types?.isEmpty == false)

        await harness.copy("second copy")
        harness.environment.settings.clearSystemClipboardOnClear = true
        await harness.environment.popupCoordinator.clearHistory(.unpinned)

        #expect(harness.pasteboard.clearCount == 1)
        #expect(harness.pasteboard.types?.isEmpty != false, "the pasteboard is empty (pbpaste prints nothing)")
        #expect(harness.pasteboard.items.isEmpty)
        await harness.tearDown()
    }

    /// F-45 vs F-42: clipAny's own clear of the pasteboard is a self-write, so the
    /// monitor never takes it for a cleared secret: the pinned item that was on the
    /// pasteboard survives. (An external clear does forget it, the control.)
    @Test func testOwnClearNotTreatedAsForget() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        harness.environment.settings.confirmBeforeClearing = false
        harness.environment.settings.clearSystemClipboardOnClear = true
        await harness.copy("pinned and current")
        let id = try #require(harness.environment.viewModel.rows.first?.id)
        _ = try await harness.environment.history.pin(id)

        await harness.environment.popupCoordinator.clearHistory(.unpinned)
        #expect(harness.pasteboard.clearCount == 1)
        await harness.poll()
        await harness.poll()

        let summaries = try await harness.environment.history.summaries(sort: .lastCopied)
        #expect(summaries.map(\.id) == [id], "the pin wasn't forgotten")

        // Control: an external clear of a fresh copy is F-42's cleared secret.
        await harness.copy("secret")
        let handled = harness.environment.capture.handledEventCount
        _ = harness.pasteboard.externalClear()
        await harness.poll()
        await harness.waitUntil { harness.environment.capture.handledEventCount > handled }
        #expect(try await harness.environment.history.summaries(sort: .lastCopied).map(\.id) == [id])
        await harness.tearDown()
    }

    /// F-43 AC4: the popup closes after clearing; a declined confirmation leaves it open.
    @Test func testPopupClosesAfterClear() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        try await fill(harness, pins: 0, unpinned: 3)
        await harness.openPopup()

        harness.confirmsClear = false
        await harness.environment.viewModel.handle(.clear(.unpinned))
        #expect(harness.popup.isOpen)
        #expect(harness.environment.viewModel.rows.count == 3)

        harness.confirmsClear = true
        await harness.environment.viewModel.handle(.clear(.unpinned))
        #expect(!harness.popup.isOpen)
        #expect(harness.clearConfirmations == [.unpinned, .unpinned])
        #expect(try await harness.environment.history.summaries(sort: .lastCopied).isEmpty)
        await harness.tearDown()
    }

    /// The footer's Clear / Clear All and the status menu's Clear History / Clear All
    /// History take the same path as the chords: the same confirmation, the same
    /// scrubbing clear, the same search resync and the popup closes.
    @Test func testFooterAndMenuClearUseSamePath() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        let menu = try #require(harness.environment.statusItem?.menu)

        // Footer › Clear.
        try await fill(harness, pins: 1, unpinned: 4)
        await harness.openPopup()
        await harness.environment.viewModel.perform(.clear)
        try await expectCleared(harness, confirmations: [.unpinned], remaining: 1)

        // Status menu › Clear History.
        try await fill(harness, pins: 0, unpinned: 4, offset: 100)
        await harness.openPopup()
        try performMenuItem(menu, StatusItemController.Identifier.clearMenuItem)
        await harness.waitUntil { harness.clearConfirmations.count == 2 && !harness.popup.isOpen }
        try await expectCleared(harness, confirmations: [.unpinned, .unpinned], remaining: 1)

        // Footer › Clear All.
        await harness.openPopup()
        await harness.environment.viewModel.perform(.clearAll)
        try await expectCleared(harness, confirmations: [.unpinned, .unpinned, .all], remaining: 0)

        // Status menu › Clear All History.
        try await fill(harness, pins: 2, unpinned: 2, offset: 200)
        try performMenuItem(menu, StatusItemController.Identifier.clearAllMenuItem)
        await harness.waitUntil { harness.clearConfirmations.count == 4 }
        await harness.waitUntil { harness.environment.viewModel.rows.isEmpty }
        try await expectCleared(harness, confirmations: [.unpinned, .unpinned, .all, .all], remaining: 0)
        await harness.tearDown()
    }

    // MARK: Helpers

    /// `pins` pinned and `unpinned` other items, straight into the store; then the
    /// search index is rebuilt (as at launch) and the list shows them all.
    private func fill(_ harness: EnvironmentHarness, pins: Int, unpinned: Int, offset: Int = 0) async throws {
        let store = try #require(harness.environment.store)
        let before = harness.environment.viewModel.rows.count
        let start = Date(timeIntervalSinceNow: -10000)
        for index in 0 ..< unpinned {
            _ = try await store.insertManualText("item \(offset + index)", at: start.addingTimeInterval(Double(offset + index)))
        }
        for index in 0 ..< pins {
            let id = try await store.insertManualText("pin \(offset + index)", at: start.addingTimeInterval(Double(offset + index)))
            try await store.setPinned(true, for: id, key: nil)
        }
        await harness.environment.capture.rebuildIndex()
        await harness.waitUntil { harness.environment.viewModel.rows.count == before + pins + unpinned }
        #expect(harness.environment.viewModel.rows.count == before + pins + unpinned)
    }

    /// ⌥⌘⌫ (or ⇧⌥⌘⌫) to the open popup, as AppKit delivers it.
    private func pressClearChord(_ harness: EnvironmentHarness, all: Bool) -> Bool {
        let modifiers: NSEvent.ModifierFlags = all ? [.command, .option, .shift] : [.command, .option]
        return harness.pressKey(UInt16(kVK_Delete), "\u{8}", modifiers: modifiers)
    }

    private func performMenuItem(_ menu: NSMenu, _ identifier: NSUserInterfaceItemIdentifier) throws {
        let item = try #require(menu.items.first { $0.identifier == identifier })
        menu.performActionForItem(at: menu.index(of: item))
    }

    private func searchCount(_ harness: EnvironmentHarness, _ query: String) async -> Int {
        await (try? harness.environment.index.search(query, mode: .exact).count) ?? -1
    }

    /// After one clear: the confirmations so far, the items left (all pins), nothing
    /// cleared left in search, and the popup closed.
    private func expectCleared(_ harness: EnvironmentHarness, confirmations: [ClearScope], remaining: Int) async throws {
        await harness.waitUntil { harness.environment.viewModel.rows.count == remaining }
        #expect(harness.clearConfirmations == confirmations)
        let summaries = try await harness.environment.history.summaries(sort: .lastCopied)
        #expect(summaries.count == remaining)
        let allPinned = summaries.allSatisfy(\.isPinned)
        #expect(allPinned)
        #expect(await searchCount(harness, "item") == 0)
        #expect(await searchCount(harness, "") == remaining)
        #expect(!harness.popup.isOpen)
    }
}

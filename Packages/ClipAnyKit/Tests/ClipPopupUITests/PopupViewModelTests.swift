import ClipHotkeys
import ClipSearch
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPopupUI

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PopupViewModelTests {
    /// F-19: the first row is selected when the popup opens.
    @Test func testFirstItemPreselectedOnOpen() async {
        let harness = await Harness(items("c", "b", "a"))
        await harness.send(.moveDown)
        harness.viewModel.didClose()

        harness.viewModel.willOpen()

        #expect(harness.titles == ["c", "b", "a"])
        #expect(harness.selectedTitle == "c")
        #expect(harness.viewModel.query.isEmpty)
    }

    /// F-14 AC1: "inv" lists only "Invoice 2024", selected.
    @Test func testTypingFiltersAndSelectsFirst() async {
        let harness = await Harness(items("Receipt", "Invoice 2024"))
        await harness.send(.moveDown)

        await harness.type("inv")

        #expect(harness.titles == ["Invoice 2024"])
        #expect(harness.selectedTitle == "Invoice 2024")
        #expect(harness.viewModel.rows.first?.titleHighlights == [0 ..< 3])
    }

    /// F-14 AC3: clearing the query restores the full list with item 1 selected.
    @Test func testClearingQueryRestoresList() async {
        let harness = await Harness(items("Receipt", "Invoice 2024", "Note"))
        await harness.type("inv")

        await harness.type("")

        #expect(harness.titles == ["Receipt", "Invoice 2024", "Note"])
        #expect(harness.selectedTitle == "Receipt")
        let noHighlights = harness.viewModel.rows.allSatisfy(\.titleHighlights.isEmpty)
        #expect(noHighlights)
    }

    /// F-19 AC1.
    @Test func testDownTwiceSelectsThird() async {
        let harness = await Harness((1 ... 10).map { FakeHistory.text(Int64($0), "item \($0)") })

        await harness.send(.moveDown, .moveDown)

        #expect(harness.selectedTitle == "item 3")
    }

    /// F-19 AC2: ↑ on the first row wraps to the last; ↓ on the last wraps to the first.
    @Test func testUpFromFirstWrapsToLast() async {
        let harness = await Harness(items("a", "b", "c"))

        await harness.send(.moveUp)
        #expect(harness.selectedTitle == "c")

        await harness.send(.moveDown)
        #expect(harness.selectedTitle == "a")
    }

    /// F-19 AC3: Page Down moves one visible page, without wrapping.
    @Test func testPageDownMovesOnePage() async {
        let harness = await Harness((1 ... 25).map { FakeHistory.text(Int64($0), "item \($0)") })
        harness.viewModel.visibleRowCount = 10

        await harness.send(.pageDown)
        #expect(harness.selectedTitle == "item 11")
        await harness.send(.pageDown, .pageDown)
        #expect(harness.selectedTitle == "item 25")
        await harness.send(.pageUp)
        #expect(harness.selectedTitle == "item 15")
        await harness.send(.pageUp, .pageUp)
        #expect(harness.selectedTitle == "item 1")
    }

    /// F-20 AC1, AC2: ⌘2 / ⌥2 select row 2 with the matching gesture.
    @Test func testQuickSelectCallsActionWithGesture() async {
        let harness = await Harness(items("c", "b", "a"))

        await harness.send(.quickSelect(2, .primary), .quickSelect(2, .alternate), .quickSelect(3, .plain))

        #expect(harness.actions.selections == [
            .init(id: ItemID(2), gesture: .primary),
            .init(id: ItemID(2), gesture: .alternate),
            .init(id: ItemID(3), gesture: .plain),
        ])
    }

    /// F-20 AC3: ⌘7 with 3 items does nothing and the popup stays open.
    @Test func testQuickSelectOutOfRangeDoesNothing() async {
        let harness = await Harness(items("c", "b", "a"))

        await harness.send(.quickSelect(7, .primary))

        #expect(harness.actions.selections.isEmpty)
        #expect(harness.actions.closeCount == 0)
        #expect(harness.selectedTitle == "c")
    }

    /// F-21: ↩ selects the current row with the primary gesture (resolved later by ActionResolver).
    @Test func testReturnSelectsWithPrimaryGesture() async {
        let harness = await Harness(items("alpha", "beta"))
        await harness.send(.moveDown)

        await harness.send(.select(.primary))

        #expect(harness.actions.selections == [.init(id: ItemID(2), gesture: .primary)])
    }

    /// F-25 AC1: item 2 is removed (and deleted in the store) and the next item is selected.
    @Test func testDeleteSelectsNextItem() async {
        let harness = await Harness(items("one", "two", "three", "four"))
        await harness.send(.moveDown)

        await harness.send(.deleteSelected)

        #expect(await harness.history.deleted == [[ItemID(2)]])
        #expect(harness.titles == ["one", "three", "four"])
        #expect(harness.selectedTitle == "three")
        // The store's update keeps the selection there.
        await harness.waitUntil { harness.titles.count == 3 }
        #expect(harness.selectedTitle == "three")
        // Deleting the last row selects the new last row.
        await harness.send(.moveUp, .moveUp, .deleteSelected)
        #expect(harness.titles == ["one", "three"])
        #expect(harness.selectedTitle == "three")
    }

    /// F-26: ⌥P pins with a free key, and unpins a pinned item.
    @Test func testTogglePinCallsEditor() async throws {
        let key = try #require(PinKey(rawValue: "K"))
        let harness = await Harness(items("one", "two", "three", "four"), pinKey: key)
        await harness.send(.moveDown, .moveDown, .moveDown)

        await harness.send(.togglePinSelected)

        #expect(await harness.history.pinCalls == [.init(pinned: true, id: ItemID(4), key: key)])
        // The store moves it into the pinned group (Top by default) with its key; the selection follows it.
        await harness.waitUntil { harness.viewModel.rows.first?.isPinned == true }
        #expect(harness.titles == ["four", "one", "two", "three"])
        #expect(harness.viewModel.rows.first?.pinKey == key)
        #expect(harness.viewModel.rows[1].startsGroup)
        #expect(harness.selectedTitle == "four")

        await harness.send(.togglePinSelected)

        #expect(await harness.history.pinCalls.last == .init(pinned: false, id: ItemID(4), key: nil))
    }

    /// I-07: ⌥P leaves the key to the store (`HistoryEditing.pin`), which never
    /// reuses a pin's key and gives None when all are used. (The store's own choice is
    /// `PinKeyAssignerTests`; since T-057 the view model no longer picks keys.)
    @Test func testRandomPinKeyIsUnused() async {
        let used = Array(PinKey.allowed.dropLast())
        let pins = used.enumerated().map { FakeHistory.text(
            Int64(100 + $0.offset),
            "pin \($0.offset)",
            pinKey: $0.element,
            pinOrder: $0.offset
        ) }
        let harness = await Harness(pins + items("free", "full"), randomPinKeys: true)

        harness.viewModel.select(ItemID(1))
        await harness.send(.togglePinSelected)
        #expect(await harness.history.pinCalls == [.init(pinned: true, id: ItemID(1), key: PinKey.allowed.last)])

        await harness.waitUntil { harness.viewModel.pinKeys.count == PinKey.allowed.count }
        harness.viewModel.select(ItemID(2))
        await harness.send(.togglePinSelected)
        #expect(await harness.history.pinCalls.last == .init(pinned: true, id: ItemID(2), key: nil))
    }

    /// F-34 AC2 / I-04: the first Esc clears the query, the second closes.
    @Test func testFirstEscClearsQuerySecondCloses() async {
        let harness = await Harness(items("alpha", "beta"))
        await harness.type("bet")

        await harness.send(.escape)
        #expect(harness.viewModel.query.isEmpty)
        #expect(harness.actions.closeCount == 0)
        #expect(harness.titles == ["alpha", "beta"])

        await harness.send(.escape)
        #expect(harness.actions.closeCount == 1)
    }

    /// EC-30: a copy arriving while open keeps the selection on the same item.
    @Test func testLiveUpdateKeepsSelectionOnSameItem() async {
        let harness = await Harness(items("a", "b", "c"))
        await harness.send(.moveDown)
        #expect(harness.selectedTitle == "b")

        await harness.history.setSummaries([FakeHistory.text(9, "new")] + items("a", "b", "c"))
        await harness.waitUntil { harness.titles.count == 4 }

        #expect(harness.titles == ["new", "a", "b", "c"])
        #expect(harness.selectedTitle == "b")

        // The selected item disappears elsewhere: the row at the same index is selected.
        await harness.history.setSummaries([FakeHistory.text(9, "new")] + items("a") + [FakeHistory.text(3, "c")])
        await harness.waitUntil { harness.titles.count == 3 }
        #expect(harness.selectedTitle == "c")
    }

    /// F-36: changing "Sort by" re-subscribes in the new order and the list reorders
    /// live, keeping the selection on the same item; a shown search follows too.
    @Test func testSortChangeReordersLive() async {
        func item(_ id: Int64, _ title: String, copies: Int) -> ClipSummary {
            let date = Date(timeIntervalSince1970: 1_800_000_000 - Double(id))
            return ClipSummary(
                id: ItemID(id), kind: .text, title: title, isPinned: false, pinKey: nil, pinOrder: nil, copyCount: copies,
                firstCopiedAt: date, lastCopiedAt: date, byteSize: 1
            )
        }
        // F-36 AC1's history, newest first: a (re-copied, 2 copies), c, b.
        let pin = FakeHistory.text(9, "pin", pinOrder: 0)
        let harness = await Harness([pin, item(1, "a", copies: 2), item(3, "c", copies: 1), item(2, "b", copies: 1)])
        #expect(harness.titles == ["pin", "a", "c", "b"])
        await harness.send(.moveDown, .moveDown)
        #expect(harness.selectedTitle == "c")

        harness.settings.sortOrder = .firstCopied
        await harness.waitUntil { harness.titles == ["pin", "b", "c", "a"] }
        #expect(harness.selectedTitle == "c")

        harness.settings.sortOrder = .copyCount
        await harness.waitUntil { harness.titles == ["pin", "a", "c", "b"] }
        #expect(await harness.history.requestedSorts == [.lastCopied, .firstCopied, .copyCount])

        // With a query shown, the hits reorder the same way.
        await harness.type("a")
        harness.settings.sortOrder = .firstCopied
        while await harness.history.requestedSorts.count < 4 {
            await Task.yield()
        }
        await harness.viewModel.pendingSearch?.value
        #expect(harness.titles == ["a"])

        // Stopped: a later change doesn't subscribe again.
        harness.viewModel.stop()
        harness.settings.sortOrder = .lastCopied
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        let sorts = await harness.history.requestedSorts
        #expect(sorts == [.lastCopied, .firstCopied, .copyCount, .firstCopied])
    }

    /// With no results nothing is selected, so the list commands do nothing. ↩ never
    /// selects an existing item either: since F-58 (T-069) it adds the query as a new
    /// item and selects that one (`testReturnWithNoResultsCreatesItem`).
    @Test func testNoResultsState() async {
        let harness = await Harness(items("alpha", "beta"))
        #expect(!harness.viewModel.noResults)

        await harness.type("zzz")

        #expect(harness.viewModel.rows.isEmpty)
        #expect(harness.viewModel.noResults)
        #expect(harness.viewModel.selection == nil)
        await harness.send(.moveDown, .deleteSelected, .togglePinSelected)
        #expect(harness.actions.selections.isEmpty)
        #expect(await harness.history.deleted.isEmpty)
        #expect(await harness.history.pinCalls.isEmpty)

        await harness.send(.select(.primary))
        let existing: Set<ItemID> = [ItemID(1), ItemID(2)]
        #expect(harness.actions.selections.count == 1)
        #expect(harness.actions.selections.allSatisfy { !existing.contains($0.id) }, "no existing item is selected")
        #expect(await harness.history.summaries(sort: .lastCopied).first?.title == "zzz")
        #expect(await harness.history.deleted.isEmpty)
    }

    /// F-28 AC1: ⌘K selects pin K (primary gesture), even when the query hides it.
    @Test func testPinChordSelectsPin() async throws {
        let key = try #require(PinKey(rawValue: "K"))
        let harness = await Harness([FakeHistory.text(5, "home", pinKey: key, pinOrder: 0)] + items("a", "b"))
        await harness.type("a")

        try await harness.send(.pin(key), .pin(#require(PinKey(rawValue: "J"))))

        #expect(harness.actions.selections == [.init(id: ItemID(5), gesture: .primary)])
    }

    /// F-27: pins at the bottom after a separator when the placement is Bottom.
    @Test func testPinPlacementBottom() async {
        let pinned = FakeHistory.text(5, "pin", pinOrder: 0)
        let harness = await Harness([pinned] + items("a", "b"))
        #expect(harness.titles == ["pin", "a", "b"])
        #expect(harness.viewModel.rows.map(\.startsGroup) == [false, true, false])

        harness.settings.pinPlacement = .bottom
        harness.viewModel.willOpen()

        #expect(harness.titles == ["a", "b", "pin"])
        #expect(harness.viewModel.rows.map(\.startsGroup) == [false, false, true])
        #expect(harness.viewModel.rows.map(\.quickSelectNumber) == [1, 2, 3])
    }

    /// F-43: the clear chords and the footer's Clear / Clear All go to the app's one
    /// clear path (confirmation, scrubbing clear, search resync and closing live there,
    /// `ClearHistoryTests`); the view model never clears the store itself.
    @Test func testClearChordsAndFooterGoToTheClearPath() async {
        let harness = await Harness([FakeHistory.text(5, "pin", pinOrder: 0)] + items("a", "b"))
        await harness.send(.clear(.unpinned), .clear(.all))
        await harness.viewModel.perform(.clear)
        await harness.viewModel.perform(.clearAll)

        #expect(harness.actions.clearRequests == [.unpinned, .all, .unpinned, .all])
        #expect(await harness.history.clearCalls.isEmpty)

        // The other footer controls reach the same actions as their shortcuts.
        await harness.viewModel.perform(.openSettings)
        await harness.viewModel.perform(.showAbout)
        await harness.viewModel.perform(.quit)
        #expect(harness.actions.settingsCount == 1)
        #expect(harness.actions.aboutCount == 1)
        #expect(harness.actions.quitCount == 1)
    }

    /// F-17 field editing, ⌘, (F-33) and the preview toggle.
    @Test func testFieldEditingSettingsAndPreview() async {
        let harness = await Harness(items("foo bar"))
        await harness.type("foo bar")

        await harness.send(.deleteWordBackward)
        #expect(harness.viewModel.query == "foo ")
        await harness.send(.deleteCharBackward)
        #expect(harness.viewModel.query == "foo")
        await harness.send(.clearQuery)
        #expect(harness.viewModel.query.isEmpty)
        #expect(PopupViewModel.deletingWordBackward("foo bar  ") == "foo ")

        await harness.send(.openSettings, .togglePreview)
        #expect(harness.actions.settingsCount == 1)
        #expect(harness.viewModel.isPreviewOpen)
        harness.viewModel.didClose()
        #expect(!harness.viewModel.isPreviewOpen)
    }

    /// Typing replaces the previous search: only the latest query's results show.
    @Test func testNewQueryReplacesPreviousSearch() async {
        let harness = await Harness(items("apple", "apricot", "banana"))

        harness.viewModel.query = "ap"
        harness.viewModel.query = "ban"
        await harness.viewModel.pendingSearch?.value

        #expect(harness.titles == ["banana"])
        harness.viewModel.select(ItemID(1))
        #expect(harness.selectedTitle == "banana")
    }
}

extension PopupViewModelTests {
    /// EC-30: several copies arriving one after the other while the popup is open, also
    /// with a search shown, never move the selection to another item.
    @Test func testCopiesArrivingWhileOpenKeepSelection() async {
        let harness = await Harness(items("apple", "banana", "apricot"))
        await harness.send(.moveDown, .moveDown)
        #expect(harness.selectedTitle == "apricot")
        let selected = harness.viewModel.selection

        var summaries = items("apple", "banana", "apricot")
        for (id, title) in [(11, "avocado"), (12, "cherry"), (13, "another")] {
            summaries.insert(FakeHistory.text(Int64(id), title), at: 0)
            await harness.history.setSummaries(summaries)
            await harness.waitUntil { harness.titles.count == summaries.count }
            #expect(harness.titles.first == title, "the list updates live")
            #expect(harness.viewModel.selection == selected)
        }

        // A search is shown: a new match joins the list, the selection stays.
        await harness.index.replaceAll(harness.history.searchDocuments())
        await harness.type("ap")
        #expect(harness.titles == ["apple", "apricot"])
        await harness.send(.moveDown)
        #expect(harness.selectedTitle == "apricot")
        summaries.insert(FakeHistory.text(14, "grape"), at: 0)
        await harness.history.setSummaries(summaries)
        await harness.index.replaceAll(harness.history.searchDocuments())
        await harness.history.setSummaries(summaries)
        await harness.waitUntil { harness.titles.contains("grape") }
        #expect(harness.titles == ["grape", "apple", "apricot"])
        #expect(harness.viewModel.selection == selected)
    }
}

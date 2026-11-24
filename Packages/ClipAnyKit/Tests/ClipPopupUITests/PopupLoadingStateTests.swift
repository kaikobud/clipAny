import AppKit
import ClipHotkeys
import ClipSearch
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import os
import SwiftUI
import Testing
@testable import ClipPopupUI

/// The popup before the history has loaded (NFR-19, human decision of 2026-11-23): a
/// visible loading state, never a false "No history yet" or "No results", and no
/// keyboard action reaches a history the user can't see.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct PopupLoadingStateTests {
    @Test func testLoadingFromOpenUntilFirstSummaries() async {
        let harness = LoadingHarness(items("alpha", "beta"))
        harness.viewModel.willOpen()
        #expect(harness.viewModel.listState == .loading)
        #expect(!harness.viewModel.noResults)

        await harness.deliverHistory()
        #expect(harness.viewModel.listState == .items)
        #expect(harness.viewModel.rows.map(\.title) == ["alpha", "beta"])
        #expect(harness.viewModel.selection == harness.viewModel.rows.first?.id)

        harness.viewModel.didClose()
        harness.viewModel.willOpen()
        #expect(harness.viewModel.listState == .items, "loaded once: no loading state on the next opening")
        // Wake (EC-13): the observation restarts over the known list.
        harness.viewModel.stop()
        harness.viewModel.start()
        #expect(harness.viewModel.listState == .items)
    }

    /// A failed summary observation isn't "loading" for ever: the popup says the history
    /// can't be read, history commands still do nothing, and it tries again (1 s, then
    /// twice as long each time) until it works.
    @Test func testFailedObservationSaysSoAndRetries() async {
        let harness = LoadingHarness(items("alpha"))
        await harness.history.failObservations(2)
        harness.viewModel.willOpen()
        await harness.deliverHistory()
        await harness.waitForRetry()
        #expect(harness.viewModel.listState == .unavailable)
        #expect(!harness.viewModel.noResults)
        #expect(harness.viewModel.handleImmediately(.select(.primary)))
        #expect(harness.actions.selections.isEmpty)

        harness.clock.advance(by: .seconds(1))
        await harness.waitForRetry()
        #expect(harness.viewModel.listState == .unavailable, "failed again")
        harness.clock.advance(by: .milliseconds(1999))
        await harness.settle()
        #expect(harness.viewModel.listState == .unavailable)
        harness.clock.advance(by: .milliseconds(1))
        await harness.settle()
        #expect(harness.viewModel.listState == .items)
        #expect(await harness.history.requestedSorts.count == 3)
    }

    /// Opening the popup tries again at once.
    @Test func testOpeningRetriesAFailedObservation() async {
        let harness = LoadingHarness(items("alpha"))
        await harness.history.failObservations(1)
        harness.viewModel.start()
        await harness.deliverHistory()
        await harness.waitForRetry()

        harness.viewModel.willOpen()
        await harness.settle()

        #expect(harness.viewModel.listState == .items)
    }

    /// A failure after the history loaded keeps the list and reconnects it.
    @Test func testLaterFailureKeepsTheListAndReconnects() async {
        let harness = LoadingHarness(items("alpha"))
        harness.viewModel.willOpen()
        await harness.deliverHistory()
        #expect(harness.viewModel.listState == .items)
        // Closed, so the preview's auto-open timer doesn't sleep on the same clock.
        harness.viewModel.didClose()
        #expect(harness.clock.sleeperCount == 0)

        await harness.history.breakObservations()
        await harness.waitForRetry()
        #expect(harness.viewModel.listState == .items)
        await harness.history.setSummaries(items("alpha", "beta"))
        harness.clock.advance(by: .seconds(1))
        await harness.settle()

        #expect(harness.viewModel.rows.map(\.title) == ["alpha", "beta"])
    }

    /// A genuinely empty history says so, but only once loaded.
    @Test func testEmptyHistoryOnlyOnceLoaded() async {
        let harness = LoadingHarness([])
        harness.viewModel.willOpen()
        #expect(harness.viewModel.listState == .loading)

        await harness.deliverHistory()
        #expect(harness.viewModel.listState == .emptyHistory)
        #expect(!harness.viewModel.noResults)
    }

    /// Return, ⌥Return, ⌥⇧Return, ⌘1…9, delete, pin, a pin's key and clear do nothing
    /// while loading, without or with a typed query, neither then nor once the
    /// history has arrived.
    @Test(arguments: ["", "typed"])
    func testActionsWhileLoadingDoNothing(query: String) async {
        let harness = LoadingHarness([FakeHistory.text(1, "alpha", pinKey: PinKey(rawValue: "B"), pinOrder: 0)] + items("x", "beta")
            .dropFirst())
        harness.viewModel.willOpen()
        harness.viewModel.query = query
        let commands: [PopupCommand] = [
            .select(.primary), .select(.alternate), .select(.plain),
            .quickSelect(1, .primary), .quickSelect(9, .alternate), .deleteSelected, .togglePinSelected,
            .toggleProtectSelected,
            .clear(.unpinned), .clear(.all),
        ] + [PinKey(rawValue: "B")].compactMap { $0.map(PopupCommand.pin) }
        #expect(commands.count == 11)
        // As the key handler runs them: at once if possible, else in a task.
        var tasks: [Task<Void, Never>] = []
        for command in commands where !harness.viewModel.handleImmediately(command) {
            tasks.append(Task { await harness.viewModel.handle(command) })
        }
        await harness.settle()
        await harness.deliverHistory()
        for task in tasks {
            await task.value
        }
        await harness.settle()

        #expect(harness.actions.selections.isEmpty)
        #expect(harness.actions.clearRequests.isEmpty)
        #expect(await harness.history.deleted.isEmpty)
        #expect(await harness.history.pinCalls.isEmpty)
        #expect(await harness.history.summaries(sort: .lastCopied).count == 2, "nothing was created")
    }

    /// Esc, Settings and moving the selection stay available while loading.
    @Test func testEscapeSettingsAndNavigationWorkWhileLoading() async {
        let harness = LoadingHarness(items("alpha"))
        harness.viewModel.willOpen()
        harness.viewModel.query = "typed"
        for command in [PopupCommand.moveDown, .moveUp, .pageDown, .pageUp, .togglePreview] {
            await harness.viewModel.handle(command)
        }
        #expect(harness.viewModel.selection == nil)
        #expect(!harness.viewModel.isPreviewOpen)
        await harness.viewModel.handle(.escape)
        #expect(harness.viewModel.query.isEmpty)
        #expect(harness.viewModel.listState == .loading)
        await harness.viewModel.handle(.escape)
        #expect(harness.actions.closeCount == 1)
        await harness.viewModel.handle(.openSettings)
        #expect(harness.actions.settingsCount == 1)
    }

    /// A query typed while loading applies once the history and its search index are
    /// there; in between it never says "No results" and never lists unmatched items.
    @Test func testQueryTypedWhileLoadingAppliesOnceLoaded() async {
        let harness = LoadingHarness(items("alpha", "beta"), indexed: false)
        harness.viewModel.searchIndexWillBuild()
        harness.viewModel.willOpen()
        harness.viewModel.query = "bet"
        await harness.settle()
        #expect(harness.viewModel.listState == .loading)

        await harness.deliverHistory()
        #expect(harness.viewModel.listState == .loading, "the list is here, its search index isn't")
        #expect(harness.viewModel.rows.isEmpty)
        #expect(harness.viewModel.handleImmediately(.select(.primary)), "↩ is taken and does nothing")

        await harness.index.replaceAll(harness.history.searchDocuments())
        harness.viewModel.searchIndexDidBuild()
        #expect(harness.viewModel.listState == .loading, "until its search has answered")
        await harness.viewModel.pendingSearch?.value
        #expect(harness.viewModel.listState == .items)
        #expect(harness.viewModel.rows.map(\.title) == ["beta"])
        #expect(harness.viewModel.selection == harness.viewModel.rows.first?.id)
        #expect(harness.viewModel.query == "bet")

        // Without a match it says so, now truthfully.
        harness.viewModel.query = "zzz"
        await harness.viewModel.pendingSearch?.value
        #expect(harness.viewModel.listState == .noResults)
    }

    /// Clearing the query before the index is built lists the history at once.
    @Test func testClearingTheQueryBeforeTheIndexIsBuiltListsTheHistory() async {
        let harness = LoadingHarness(items("alpha", "beta"), indexed: false)
        harness.viewModel.searchIndexWillBuild()
        harness.viewModel.willOpen()
        harness.viewModel.query = "bet"
        await harness.deliverHistory()
        harness.viewModel.query = ""
        #expect(harness.viewModel.listState == .items)
        #expect(harness.viewModel.rows.count == 2)
        harness.viewModel.searchIndexDidBuild()
        #expect(harness.viewModel.rows.count == 2)
    }

    /// Each message is distinct, readable text, and says what is true.
    @Test func testMessages() {
        #expect(PopupListState.loading.message == "Loading history…")
        #expect(PopupListState.emptyHistory.message == "No history yet. Copy something to see it here.")
        #expect(PopupListState.noResults.message == "No results")
        #expect(PopupListState.items.message == nil)
        #expect(Set(PopupListState.allCases.map(\.identifier)).count == PopupListState.allCases.count)
        #expect(PopupListState.loading.identifier == "loadingHistory")
    }

    /// The loading message is visible in light and in dark appearance.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func testLoadingMessageIsVisibleInLightAndDark(appearance: NSAppearance.Name) throws {
        let view = ListMessageView(message: PopupListState.loading.message ?? "", identifier: "loadingHistory")
            .frame(width: 300, height: 120)
            .background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 300, height: 120)
        host.appearance = NSAppearance(named: appearance)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        var luminances: [CGFloat] = []
        for column in 0 ..< bitmap.pixelsWide {
            for row in 0 ..< bitmap.pixelsHigh {
                if let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.sRGB), color.alphaComponent > 0.5 {
                    luminances.append(0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent)
                }
            }
        }
        let background = try #require(luminances.first)
        #expect(appearance == .darkAqua ? background < 0.4 : background > 0.6, "rendered in \(appearance.rawValue)")
        let text = luminances.filter { abs($0 - background) > 0.3 }
        #expect(text.count > 50, "\(text.count) text pixels stand out from the background")
    }
}

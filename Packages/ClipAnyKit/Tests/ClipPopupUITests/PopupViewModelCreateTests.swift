import ClipHistory
import ClipMonitor
import ClipSearch
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPopupUI

/// "Create item from search text" (F-58) over a real store, a real search index and,
/// for the copy, the real `PasteboardService` on a `FakePasteboard` watched by a real
/// `ClipboardMonitor` (never the general pasteboard).
@MainActor
private final class CreateHarness {
    let store: HistoryStore
    let index = SearchIndex()
    let fake = FakePasteboard()
    let pasteboard: PasteboardService
    let monitor: ClipboardMonitor
    let actions: CopyingActions
    let suiteName = "test-\(UUID().uuidString)"
    let settings: SettingsStore
    let viewModel: PopupViewModel

    /// `texts` become items 1…n (item 1 newest), recorded like copies.
    init(_ texts: [String], configure: (SettingsStore) -> Void = { _ in }) async throws {
        store = try HistoryStore.inMemory()
        // In the past, so the item typed now is the newest.
        let start = Date().addingTimeInterval(-3600)
        for (offset, text) in texts.reversed().enumerated() {
            _ = try await store.insertManualText(text, at: start.addingTimeInterval(Double(offset)))
        }
        let fake = fake
        pasteboard = PasteboardService { fake }
        monitor = ClipboardMonitor(
            pasteboard: pasteboard,
            recorder: store,
            frontmost: NoFrontmostApp(),
            clock: ManualClock(),
            rules: CaptureRules()
        )
        actions = CopyingActions(reader: store, pasteboard: pasteboard)
        settings = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
        settings.previewAutoOpen = false
        configure(settings)
        viewModel = PopupViewModel(reader: store, editor: store, search: index, settings: settings, actions: actions, clock: ManualClock())
        try await index.replaceAll(store.searchDocuments())
        // The monitor's baseline: whatever the pasteboard holds now is not a copy.
        await monitor.tick()
        viewModel.willOpen()
        await waitUntil { !self.viewModel.isLoading && self.viewModel.rows.count == texts.count }
    }

    deinit {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    func type(_ text: String) async {
        viewModel.query = text
        await viewModel.pendingSearch?.value
    }

    func summaries() async throws -> [ClipSummary] {
        try await store.summaries(sort: .lastCopied)
    }

    /// Lets the store's observation deliver, for at most 10 s.
    func waitUntil(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(10)
        while !condition(), ContinuousClock.now < deadline {
            await Task.yield()
        }
    }
}

/// No frontmost app.
private struct NoFrontmostApp: FrontmostAppProviding {
    func current() -> AppIdentity? {
        nil
    }
}

/// Selecting copies the item the way the app's `PopupCoordinator` does for a copy:
/// its content, loaded from the store, written through the pasteboard service as
/// clipAny's own write of that item.
@MainActor
private final class CopyingActions: PopupActions {
    let reader: any HistoryReading
    let pasteboard: PasteboardService
    private(set) var selections: [(id: ItemID, gesture: SelectGesture)] = []

    init(reader: any HistoryReading, pasteboard: PasteboardService) {
        self.reader = reader
        self.pasteboard = pasteboard
    }

    func select(_ id: ItemID, gesture: SelectGesture) async {
        selections.append((id, gesture))
        guard let content = try? await reader.content(for: id) else { return }
        _ = await pasteboard.write(content, mode: .full)
    }

    func openSettings() {}
    func quit() {}
    func showAbout() {}
    func clearHistory(_: ClearScope) async {}
    func copyText(_: String, from _: ItemID) async {}
    func saveImage(_: ItemID) async {}
    func closePopup() {}
}

extension PopupViewModelTests {
    /// F-58 AC1: no item matches "new note"; ↩ adds a text item "new note" as item 1,
    /// searchable at once, and selects it with the ↩ gesture.
    @Test func testReturnWithNoResultsCreatesItem() async throws {
        let harness = try await CreateHarness(["alpha", "beta"])
        await harness.type("new note")
        #expect(harness.viewModel.noResults)
        #expect(harness.viewModel.selection == nil)

        await harness.viewModel.handle(.select(.primary))

        let summaries = try await harness.summaries()
        #expect(summaries.map(\.title) == ["new note", "alpha", "beta"])
        #expect(summaries.first?.kind == .text)
        let id = try #require(summaries.first?.id)
        #expect(harness.actions.selections.map(\.id) == [id])
        #expect(harness.actions.selections.first?.gesture == .primary)
        #expect(try await harness.store.content(for: id).plainText == "new note")
        // Indexed: the shown query now finds it, and so does a new search.
        #expect(try await harness.index.search("new note", mode: .exact).map(\.id) == [id])
        await harness.waitUntil { harness.viewModel.rows.map(\.id) == [id] }
        #expect(harness.viewModel.rows.map(\.title) == ["new note"])
    }

    /// F-58 AC1, EC-25: the new item ends up on the pasteboard, and that write is
    /// clipAny's own: the monitor's next poll only touches the item, so it is not
    /// recorded a second time (one item, copy count 1).
    @Test func testCreatedItemIsCopiedToPasteboard() async throws {
        let harness = try await CreateHarness(["alpha", "beta"])
        await harness.type("new note")
        await harness.viewModel.handle(.select(.primary))

        let written = harness.fake.items.flatMap(\.self).first { $0.type == PasteboardType.plainText }
        #expect(written.flatMap { String(bytes: $0.data, encoding: .utf8) } == "new note")

        var events = harness.monitor.events.makeAsyncIterator()
        await harness.monitor.tick()
        let id = try #require(try await harness.summaries().first?.id)
        #expect(await events.next() == .touched(id))
        let summaries = try await harness.summaries()
        #expect(summaries.map(\.title) == ["new note", "alpha", "beta"])
        #expect(summaries.first?.copyCount == 1)
    }

    /// A query of only spaces does nothing on ↩: nothing stored, selected or copied.
    /// Nor does ↩ with an empty query and an empty history.
    @Test func testWhitespaceQueryDoesNothing() async throws {
        let harness = try await CreateHarness(["alpha", "beta"])
        await harness.type("   ")
        #expect(harness.viewModel.noResults)
        await harness.viewModel.handle(.select(.primary))
        #expect(try await harness.summaries().map(\.title) == ["alpha", "beta"])
        #expect(harness.actions.selections.isEmpty)
        #expect(harness.fake.items.isEmpty)

        let empty = try await CreateHarness([])
        await empty.viewModel.handle(.select(.primary))
        #expect(try await empty.summaries().isEmpty)
        #expect(empty.actions.selections.isEmpty)
    }

    /// The item takes the store's normal record path: an identical item is merged
    /// (not duplicated), the history size limit evicts the oldest item (never the new
    /// one) and drops it from the index, and a query over the maximum item size isn't
    /// stored when oversized copies are skipped.
    @Test func testCreatedItemGoesThroughStorePath() async throws {
        // Size limit: two items allowed.
        let limited = try await CreateHarness(["alpha", "beta"]) { $0.historySize = 2 }
        await limited.type("gamma")
        await limited.viewModel.handle(.select(.primary))
        #expect(try await limited.summaries().map(\.title) == ["gamma", "alpha"])
        #expect(try await limited.index.search("beta", mode: .exact).isEmpty, "the evicted item left the index")

        // Merge: "a+b" as a regular expression matches nothing, but the item exists.
        let merging = try await CreateHarness(["a+b", "other"]) { $0.searchMode = .regex }
        await merging.type("a+b")
        #expect(merging.viewModel.noResults)
        await merging.viewModel.handle(.select(.primary))
        let merged = try await merging.summaries()
        #expect(merged.map(\.title) == ["a+b", "other"])
        #expect(merged.first?.copyCount == 2)

        // Over the maximum item size (1 MB) with "Skip": nothing stored or copied.
        let large = try await CreateHarness(["alpha"]) { $0.maxItemSizeMB = 1 }
        await large.type(String(repeating: "x", count: 1_048_577))
        await large.viewModel.handle(.select(.primary))
        #expect(try await large.summaries().map(\.title) == ["alpha"])
        #expect(large.actions.selections.isEmpty)
    }
}

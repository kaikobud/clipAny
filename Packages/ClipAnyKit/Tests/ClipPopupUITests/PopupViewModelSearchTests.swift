import ClipSearch
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import os
import Testing
@testable import ClipPopupUI

/// A `SearchServing` that records the mode of every search and delegates to an index.
final class SpySearch: SearchServing {
    let index: SearchIndex
    private let calls = OSAllocatedUnfairLock(initialState: [SearchMode]())

    init(_ index: SearchIndex) {
        self.index = index
    }

    var modes: [SearchMode] {
        calls.withLock { $0 }
    }

    func replaceAll(_ docs: [SearchDocument]) async {
        await index.replaceAll(docs)
    }

    func upsert(_ doc: SearchDocument) async {
        await index.upsert(doc)
    }

    func remove(_ ids: Set<ItemID>) async {
        await index.remove(ids)
    }

    func search(_ query: String, mode: SearchMode) async throws -> [SearchHit] {
        calls.withLock { $0.append(mode) }
        return try await index.search(query, mode: mode)
    }
}

extension Harness {
    /// Changes the search mode in Settings and waits until the view model has
    /// reacted (it searches a shown query again).
    func setMode(_ mode: SearchModeSetting) async {
        settings.searchMode = mode
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        await viewModel.pendingSearch?.value
    }
}

/// F-15: the search mode comes from settings; results keep the pin grouping and are
/// ordered per I-08.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PopupViewModelSearchTests {
    @Test func testDefaultModeExact() async {
        let harness = await Harness(items("hello world", "help"))
        #expect(harness.settings.searchMode == .exact)
        #expect(harness.viewModel.searchMode == .exact)

        await harness.type("hlo")

        // Exact: "hlo" is not a substring of anything (F-15 AC1).
        #expect(harness.spy.modes == [.exact])
        #expect(harness.viewModel.noResults)
    }

    /// NFR-02 / architecture §6: every query change is one `searchKeystroke`
    /// interval, ended after its rows are rebuilt; a replaced keystroke ends too.
    @Test func testSearchKeystrokeSignpostEndsAfterResults() async {
        let recorder = SignpostRecorder()
        let harness = await Harness(items("hello world", "help"), signposts: recorder.signposter())
        #expect(recorder.events.isEmpty, "opening with an empty query searches nothing")

        harness.viewModel.query = "h"
        harness.viewModel.query = "he"
        await harness.viewModel.pendingSearch?.value
        #expect(harness.titles == ["hello world", "help"])
        let events = recorder.events(.searchKeystroke)
        #expect(events.count == 4)
        #expect(events.filter { $0.phase == .begin }.count == 2)
        #expect(events.last?.phase == .end)
        #expect(recorder.durations(.searchKeystroke).count == 2)
    }

    @Test func testModeSettingSelectsEngine() async {
        let harness = await Harness(items("hello world", "help", "555-1234", "call 555-1234"))
        await harness.setMode(.fuzzy)
        await harness.type("hlo")
        // F-15 AC2.
        #expect(harness.titles == ["hello world"])

        await harness.type("")
        await harness.setMode(.regex)
        await harness.type(#"^\d{3}-\d{4}$"#)
        // F-15 AC3.
        #expect(harness.titles == ["555-1234"])

        await harness.type("")
        await harness.setMode(.mixed)
        await harness.type("hlwd")
        // F-15 AC7 through the view model.
        #expect(harness.titles == ["hello world"])
        #expect(harness.spy.modes == [.fuzzy, .regex, .mixed])
    }

    /// Changing the mode in Settings while a query is shown searches again.
    @Test func testModeChangeResearchesCurrentQuery() async {
        let harness = await Harness(items("hello world", "help"))
        await harness.type("hlo")
        #expect(harness.titles.isEmpty)

        await harness.setMode(.fuzzy)
        await harness.waitUntil { harness.titles == ["hello world"] }

        #expect(harness.spy.modes == [.exact, .fuzzy])
        #expect(harness.selectedTitle == "hello world")
    }

    @Test func testInvalidRegexShowsNoResultsState() async {
        let harness = await Harness(items("(parenthesis)", "plain"))
        await harness.setMode(.regex)

        // F-15 AC4: no crash; the list shows the "no results" state.
        await harness.type("(")

        #expect(harness.viewModel.rows.isEmpty)
        #expect(harness.viewModel.noResults)
        #expect(harness.viewModel.selection == nil)
        await harness.type("\\(")
        #expect(harness.titles == ["(parenthesis)"])
    }

    @Test func testFuzzyOrdersByScoreWithinGroups() async {
        // Newest first: a scattered match, then a boundary match, then a consecutive one.
        let harness = await Harness(items("axbxc scattered", "x abc boundary", "abc consecutive"))
        await harness.setMode(.fuzzy)

        await harness.type("abc")

        // I-08: Fuzzy orders by score, best first; the best row is selected.
        #expect(harness.titles == ["abc consecutive", "x abc boundary", "axbxc scattered"])
        #expect(harness.selectedTitle == "abc consecutive")

        // Exact keeps the active sort (newest first); the shown query is searched again.
        await harness.setMode(.exact)
        #expect(harness.titles == ["x abc boundary", "abc consecutive"])
    }

    @Test func testResultsKeepPinGrouping() async {
        let pins = [FakeHistory.text(10, "abc pinned scattered a.b.c", pinOrder: 0), FakeHistory.text(11, "abc pin", pinOrder: 1)]
        let harness = await Harness(pins + items("axbxc unpinned", "abc unpinned"))
        await harness.setMode(.fuzzy)

        await harness.type("abc")

        // Pins stay together above the unpinned group (F-27), each group ranked by score.
        let rows = harness.viewModel.rows
        let pinned = rows.map(\.isPinned)
        #expect(pinned == [true, true, false, false])
        #expect(harness.titles.suffix(2) == ["abc unpinned", "axbxc unpinned"])
        #expect(rows.map(\.startsGroup) == [false, false, true, false])

        harness.settings.pinPlacement = .bottom
        await harness.setMode(.exact)
        await harness.type("abc ")
        #expect(harness.titles == ["abc unpinned", "abc pinned scattered a.b.c", "abc pin"])
    }
}

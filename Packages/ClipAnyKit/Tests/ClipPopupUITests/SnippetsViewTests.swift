import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPopupUI

/// The popup's snippets (F-64): out of the history list; ⌘0 shows them alone.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SnippetsViewTests {
    /// The history "alpha", "beta" and two snippets, indexed for search.
    private static func harness() async throws -> (Harness, kai: ItemID) {
        let harness = await Harness(items("alpha", "beta"))
        let kai = try await harness.history.insertSnippet("Kind regards, Kai", at: Date())
        try await harness.history.insertSnippet("Best, K.", at: Date())
        await harness.index.replaceAll(harness.history.searchDocuments())
        // Both publishes of each insert (as an item, then as a snippet) have arrived.
        await harness.waitUntil { harness.viewModel.summaries.filter { $0.collection == .snippet }.count == 2 }
        return (harness, kai)
    }

    /// F-64 AC2: ⌘0 shows only the snippets (by title, the first selected, searchable,
    /// ⌘1 on the first); ⌘0 again shows the history, without them.
    @Test func testCommandZeroShowsOnlySnippets() async throws {
        let (harness, kai) = try await Self.harness()
        #expect(harness.titles == ["alpha", "beta"], "the history list has no snippets")

        await harness.send(.toggleSnippets)
        #expect(harness.viewModel.showsSnippets)
        #expect(harness.titles == ["Best, K.", "Kind regards, Kai"])
        #expect(harness.selectedTitle == "Best, K.")

        await harness.type("kai")
        #expect(harness.titles == ["Kind regards, Kai"])
        await harness.send(.quickSelect(1, .primary))
        #expect(harness.actions.selections.last?.id == kai)
        await harness.type("")

        await harness.send(.toggleSnippets)
        #expect(!harness.viewModel.showsSnippets)
        #expect(harness.titles == ["alpha", "beta"])
        #expect(harness.selectedTitle == "alpha")
    }

    /// Each opening starts with the history.
    @Test func testEachOpeningStartsWithTheHistory() async throws {
        let (harness, _) = try await Self.harness()
        await harness.send(.toggleSnippets)
        harness.viewModel.didClose()
        harness.viewModel.willOpen()
        #expect(!harness.viewModel.showsSnippets)
        #expect(harness.titles == ["alpha", "beta"])
    }

    /// No snippets: the list says so, and how to add one.
    @Test func testEmptySnippetsSaySo() async {
        let harness = await Harness(items("alpha"))
        await harness.send(.toggleSnippets)
        #expect(harness.titles.isEmpty)
        #expect(harness.viewModel.listState == .emptySnippets)
        #expect(PopupListState.emptySnippets.message?.hasPrefix("No snippets yet.") == true)
    }

    /// A snippet is never pinned or protected from the popup (⌥P, ⌥L do nothing).
    @Test func testSnippetIsNeitherPinnedNorProtected() async throws {
        let (harness, _) = try await Self.harness()
        await harness.send(.toggleSnippets, .togglePinSelected, .toggleProtectSelected)
        #expect(await harness.history.pinCalls.isEmpty)
        let snippets = await harness.history.summaries(sort: .lastCopied).filter { $0.collection == .snippet }
        #expect(snippets.allSatisfy { !$0.isPinned && !$0.isProtected })
    }

    /// "Add to Snippets" in the preview: the item leaves the history list (and its pin)
    /// and shows with ⌘0. Offered only for history items.
    @Test func testAddToSnippetsFromThePreview() async {
        let harness = await Harness(items("alpha", "beta"), pinKey: PinKey(rawValue: "B"))
        await harness.send(.togglePinSelected)
        await harness.send(.togglePreview)
        let preview = harness.viewModel.preview
        await harness.waitUntil { preview.canAddToSnippets }
        await preview.addToSnippets()
        await harness.waitUntil { harness.titles == ["beta"] }
        let alpha = await harness.history.summaries(sort: .lastCopied).first { $0.title == "alpha" }
        #expect(alpha?.isPinned == false && alpha?.collection == .snippet)

        await harness.send(.toggleSnippets)
        #expect(harness.titles == ["alpha"])
        await harness.waitUntil { harness.viewModel.preview.summary?.collection == ItemCollection.snippet }
        #expect(!preview.canAddToSnippets, "a snippet isn't offered again")
    }
}

import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipHistory

/// The snippets group (F-64): items kept apart from the history.
struct SnippetsTests {
    /// F-64 AC1: "Kind regards, Kai" added to Snippets is a snippet, listed after the
    /// history (by title), and not among the history's positions (F-60).
    @Test func testAddSnippetShowsInSection() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 2)
        let snippet = try await store.insertSnippet("Kind regards, Kai", at: Fixtures.time(50))
        try await store.insertSnippet("Best, K.", at: Fixtures.time(51))

        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.filter { $0.collection == .history }.map(\.id) == [ids[1], ids[0]])
        #expect(summaries.suffix(2).map(\.title) == ["Best, K.", "Kind regards, Kai"], "snippets come last, by title")
        #expect(summaries.first { $0.id == snippet }?.collection == .snippet)
        #expect(try await store.summary(at: 1, sort: .lastCopied)?.id == ids[1])
        #expect(try await store.summary(at: 3, sort: .lastCopied) == nil, "snippets have no history position")
        #expect(try await store.searchDocuments().contains { $0.id == snippet }, "the snippets view can search them")
    }

    /// F-64 AC1: "Clear" and "Clear all" leave snippets.
    @Test func testSnippetSurvivesClearAll() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 3)
        _ = try await store.pin(ids[0])
        let snippet = try await store.insertSnippet("Kind regards, Kai", at: Fixtures.time(50))
        #expect(try await store.clear(.unpinned) == 2)
        #expect(try await store.clear(.all) == 1)
        #expect(try await store.summaries(sort: .lastCopied).map(\.id) == [snippet])
    }

    /// F-64 AC1: never evicted, and not counted toward the size limit.
    @Test func testSnippetNeverEvicted() async throws {
        let store = try HistoryStore.inMemory()
        let policy = RetentionPolicy(historyLimit: 3, sort: .lastCopied)
        let snippet = try await store.insertSnippet("Kind regards, Kai", at: Fixtures.time(0))
        try await Fixtures.recordTexts(store, count: 10, prefix: "copy", start: 1, policy: policy)
        #expect(try await Fixtures.titles(store) == ["copy9", "copy8", "copy7", "Kind regards, Kai"])
        #expect(try await store.applyRetention(RetentionPolicy(historyLimit: 0, sort: .lastCopied)).count == 3)
        #expect(try await store.summaries(sort: .lastCopied).map(\.id) == [snippet])
    }

    /// A pinned history item added to Snippets loses its pin and key; text that is
    /// already an item becomes the snippet rather than a second item (content is unique).
    @Test func testAddingAnItemMovesItIntoSnippets() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 2)
        _ = try await store.pin(ids[0])
        try await store.addToSnippets(ids[0])
        let moved = try #require(try await store.summaries(sort: .lastCopied).first { $0.id == ids[0] })
        #expect(moved.collection == .snippet && !moved.isPinned && moved.pinKey == nil && moved.pinOrder == nil)

        let title = try #require(try await store.summaries(sort: .lastCopied).first { $0.id == ids[1] }?.title)
        #expect(try await store.insertSnippet(title, at: Fixtures.time(90)) == ids[1])
        #expect(try await store.summaries(sort: .lastCopied).allSatisfy { $0.collection == .snippet })
        await #expect(throws: HistoryStoreError.notFound(ItemID(999))) { try await store.addToSnippets(ItemID(999)) }
    }

    /// NFR-13: deleting a snippet, its only way out, scrubs it from every file.
    @Test func testSnippetDeletionScrubs() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let needle = Data("ZZ-SNIPPET-SECRET".utf8)
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        let snippet = try await store.insertSnippet("ZZ-SNIPPET-SECRET", at: Fixtures.time(0))
        try await Fixtures.recordTexts(store, count: 3, prefix: "neighbour", start: 10)
        #expect(try !temp.filesContaining(needle).isEmpty)
        try await store.delete([snippet])
        try await store.close()
        #expect(try temp.filesContaining(needle).isEmpty)
    }
}

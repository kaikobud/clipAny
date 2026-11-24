import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipHistory

/// Protected items (F-67).
struct HistoryStoreProtectTests {
    /// F-67 AC1: history size 5, "x" protected, 10 new copies: "x" remains, in its sorted
    /// position, and doesn't count toward the limit.
    @Test func testProtectedSurvivesEviction() async throws {
        let store = try HistoryStore.inMemory()
        let policy = RetentionPolicy(historyLimit: 5, sort: .lastCopied)
        let protected = try await store.record(Fixtures.text("x", at: 0), policy: policy).id
        try await store.setProtected(true, for: protected)
        try await Fixtures.recordTexts(store, count: 10, prefix: "copy", start: 1, policy: policy)
        #expect(try await Fixtures.titles(store) == ["copy9", "copy8", "copy7", "copy6", "copy5", "x"])
        #expect(try await Fixtures.titles(store, sort: .firstCopied) == ["x", "copy5", "copy6", "copy7", "copy8", "copy9"])

        // Copied again it moves like any item, still protected.
        _ = try await store.record(Fixtures.text("x", at: 100), policy: policy)
        let first = try #require(try await store.summaries(sort: .lastCopied).first)
        #expect(first.id == protected && first.isProtected && !first.isPinned)

        // Unprotected, it is an ordinary item again: the sixth, so the oldest goes.
        try await store.setProtected(false, for: protected)
        #expect(try await store.applyRetention(policy).count == 1)
        #expect(try await Fixtures.titles(store) == ["x", "copy9", "copy8", "copy7", "copy6"])
        await #expect(throws: HistoryStoreError.notFound(ItemID(999))) { try await store.setProtected(true, for: ItemID(999)) }
    }

    /// F-67 AC2.
    @Test func testClearKeepsProtected() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 4)
        try await store.setProtected(true, for: ids[1])
        _ = try await store.pin(ids[2])
        #expect(try await store.clear(.unpinned) == 2)
        #expect(try await Set(store.summaries(sort: .lastCopied).map(\.id)) == [ids[1], ids[2]])
    }

    /// F-67 AC2, F-65: "Clear all" removes it, and nothing of it stays in a file.
    @Test func testClearAllRemovesProtected() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let needle = Data("ZZ-SECRET-123".utf8)
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        let id = try await store.record(Fixtures.text("ZZ-SECRET-123"), policy: Fixtures.policy200).id
        try await store.setProtected(true, for: id)
        #expect(try !temp.filesContaining(needle).isEmpty)
        #expect(try await store.clear(.all) == 1)
        try await store.close()
        #expect(try temp.filesContaining(needle).isEmpty)
    }
}

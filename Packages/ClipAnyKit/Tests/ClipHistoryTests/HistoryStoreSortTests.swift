import ClipShared
import Foundation
import GRDB
import Testing
@testable import ClipHistory

/// F-36: the three sort orders, and eviction following the active one.
@Suite(.timeLimit(.minutes(1)))
struct HistoryStoreSortTests {
    @Test func testLastFirstAndCountOrders() async throws {
        let store = try HistoryStore.inMemory()
        // F-36 AC1: copied in order a, b, c, then "a" re-copied.
        for (offset, text) in ["a", "b", "c", "a"].enumerated() {
            try await store.record(Fixtures.text(text, at: Double(offset)), policy: Fixtures.policy200)
        }

        #expect(try await Fixtures.titles(store, sort: .lastCopied) == ["a", "c", "b"])
        #expect(try await Fixtures.titles(store, sort: .firstCopied) == ["a", "b", "c"])
        let byCount = try await store.summaries(sort: .copyCount)
        #expect(byCount.first?.title == "a")
        #expect(byCount.first?.copyCount == 2)
        // Ties in the copy count go by the most recent copy.
        #expect(byCount.map(\.title) == ["a", "c", "b"])

        // Pins stay first, in pin order, under every sort (§4.5).
        let ids = try await store.summaries(sort: .lastCopied).map(\.id)
        try await store.setPinned(true, for: ids[2], key: nil)
        for sort in ClipShared.SortOrder.allCases {
            #expect(try await store.summaries(sort: sort).first?.title == "b", "\(sort)")
        }
        // The live stream follows the requested sort too.
        var changes = store.summaryChanges(sort: .firstCopied).makeAsyncIterator()
        #expect(try await changes.next()?.map(\.title) == ["b", "a", "c"])
    }

    /// F-36 AC2: after the sort changes, the next copy evicts from the end of the new
    /// order, and never the copy just recorded (I-03).
    @Test func testEvictionFollowsSortAfterChange() async throws {
        let store = try HistoryStore.inMemory()
        let byLast = RetentionPolicy(historyLimit: 3, sort: .lastCopied)
        try await store.record(Fixtures.text("a", at: 1), policy: byLast)
        try await store.record(Fixtures.text("a", at: 2), policy: byLast)
        try await store.record(Fixtures.text("a", at: 3), policy: byLast) // a: 3 copies, oldest first copy
        try await store.record(Fixtures.text("b", at: 4), policy: byLast)
        try await store.record(Fixtures.text("c", at: 5), policy: byLast)
        #expect(try await Fixtures.titles(store, sort: .lastCopied) == ["c", "b", "a"])

        // Number of copies: b and c have 1 copy each; b (older) is the end of the list.
        let byCount = RetentionPolicy(historyLimit: 3, sort: .copyCount)
        let counted = try await store.record(Fixtures.text("d", at: 6), policy: byCount)
        #expect(try await Fixtures.titles(store, sort: .copyCount) == ["a", "d", "c"])
        #expect(counted.evicted.count == 1)

        // First copied: the list ascends, so the end is the newest first copy other
        // than the new item: "d".
        let byFirst = RetentionPolicy(historyLimit: 3, sort: .firstCopied)
        let first = try await store.record(Fixtures.text("e", at: 7), policy: byFirst)
        #expect(try await Fixtures.titles(store, sort: .firstCopied) == ["a", "c", "e"])
        #expect(first.evicted.count == 1)

        // Last copied again: "a" was copied longest ago, even with 3 copies.
        let lastAgain = try await store.record(Fixtures.text("f", at: 8), policy: byLast)
        #expect(try await Fixtures.titles(store, sort: .lastCopied) == ["f", "e", "c"])
        #expect(lastAgain.evicted.count == 1)

        // applyRetention (a lowered limit) follows the given sort as well.
        let evicted = try await store.applyRetention(RetentionPolicy(historyLimit: 2, sort: .firstCopied))
        #expect(evicted.count == 1)
        #expect(try await Fixtures.titles(store, sort: .firstCopied) == ["c", "e"])
    }

    /// §4.1: each sort is served by its index (the id tie-breaker only sorts ties).
    @Test func testSortQueriesUseIndexes() async throws {
        let store = try HistoryStore.inMemory()
        let expected: [ClipShared.SortOrder: String] = [
            .lastCopied: "item_pin_lastCopied", .firstCopied: "item_pin_firstCopied", .copyCount: "item_pin_copyCount",
        ]
        for sort in ClipShared.SortOrder.allCases {
            let index = try #require(expected[sort])
            let plans = try await store.writer.read { database in
                let display = "SELECT id FROM item WHERE isPinned = 0 ORDER BY \(SummaryQuery.displayOrder(sort))"
                let eviction = "SELECT id FROM item WHERE isPinned = 0 AND id IS NOT 1 ORDER BY \(Eviction.evictionOrder(sort)) LIMIT 1"
                return try [display, eviction].map { sql in
                    try Row.fetchAll(database, sql: "EXPLAIN QUERY PLAN " + sql).map { row -> String in row["detail"] }
                        .joined(separator: "; ")
                }
            }
            for plan in plans {
                #expect(plan.contains("INDEX \(index)"), "\(sort): \(plan)")
                #expect(!plan.contains("SCAN item"), "\(sort): \(plan)")
            }
        }
    }
}

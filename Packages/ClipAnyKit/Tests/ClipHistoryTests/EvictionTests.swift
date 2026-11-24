import ClipShared
import Foundation
import GRDB
import Testing
@testable import ClipHistory

/// Which items the size limit may remove, with the v2 columns (architecture §4.4).
struct EvictionTests {
    /// v2 (T-091, §4.4): protected items and snippets don't count toward the limit and
    /// are never evicted, in every sort.
    @Test(arguments: ClipShared.SortOrder.allCases)
    func testProtectedAndSnippetsAreNoEvictionCandidates(_ sort: ClipShared.SortOrder) async throws {
        let store = try HistoryStore.inMemory()
        let policy = RetentionPolicy(historyLimit: 3, sort: sort)
        let ids = try await Fixtures.recordTexts(store, count: 3, policy: policy)
        try await Fixtures.protect(store, [ids[0]])
        try await Fixtures.makeSnippets(store, [ids[1]])

        // One candidate is left, so two more fit.
        for index in 0 ..< 2 {
            let outcome = try await store.record(Fixtures.text("more\(index)", at: Double(10 + index)), policy: policy)
            #expect(outcome.evicted.isEmpty)
        }
        let outcome = try await store.record(Fixtures.text("over", at: 20), policy: policy)
        #expect(outcome.evicted.count == 1)
        #expect(!outcome.evicted.contains(ids[0]) && !outcome.evicted.contains(ids[1]))
        #expect(try await store.applyRetention(RetentionPolicy(historyLimit: 0, sort: sort)).count == 3)
        #expect(try await Set(store.summaries(sort: sort).map(\.id)) == [ids[0], ids[1]])
    }

    /// Counting the candidates runs on every recorded copy. It must read an index only:
    /// the v2 columns come after the thumbnail and the search text in a row, so reading
    /// them from the table would walk through those bytes of up to 9,999 rows.
    @Test func testEvictionCountReadsOnlyAnIndex() async throws {
        let store = try HistoryStore.inMemory()
        let plan = try await store.writer.read { database in
            try Row.fetchAll(database, sql: "EXPLAIN QUERY PLAN " + Eviction.candidateCountSQL).map { $0["detail"] as String }
        }
        #expect(plan.count == 1)
        #expect(plan.first?.contains("USING COVERING INDEX item_evictable") == true, "\(plan)")
    }
}

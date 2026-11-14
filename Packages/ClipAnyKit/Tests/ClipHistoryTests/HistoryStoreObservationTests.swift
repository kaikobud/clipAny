import ClipShared
import ClipTestSupport
import Foundation
import GRDB
import os
import Testing
@testable import ClipHistory

@Suite(.timeLimit(.minutes(1)))
struct HistoryStoreObservationTests {
    @Test func testSummaryChangesEmitsOnRecord() async throws {
        let store = try HistoryStore.inMemory()
        try await store.record(Fixtures.text("first", at: 1), policy: Fixtures.policy200)
        var changes = store.summaryChanges(sort: .lastCopied).makeAsyncIterator()

        let initial = try await changes.next()
        #expect(initial?.map(\.title) == ["first"])

        try await store.record(Fixtures.text("second", at: 2), policy: Fixtures.policy200)
        let afterRecord = try await changes.next()
        #expect(afterRecord?.map(\.title) == ["second", "first"])

        // Merges, pins and deletes emit too.
        try await store.record(Fixtures.text("first", at: 3), policy: Fixtures.policy200)
        #expect(try await changes.next()?.map(\.title) == ["first", "second"])
        let second = try #require(afterRecord?.first?.id)
        try await store.setPinned(true, for: second, key: nil)
        #expect(try await changes.next()?.map(\.isPinned) == [true, false])
        try await store.delete([second])
        #expect(try await changes.next()?.map(\.title) == ["first"])
    }

    @Test func testSummaryChangesOnDiskAcrossConnections() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        var changes = store.summaryChanges(sort: .firstCopied).makeAsyncIterator()
        #expect(try await changes.next()?.isEmpty == true)
        try await store.record(Fixtures.text("a", at: 1), policy: Fixtures.policy200)
        #expect(try await changes.next()?.map(\.title) == ["a"])
        try await store.record(Fixtures.text("b", at: 2), policy: Fixtures.policy200)
        #expect(try await changes.next()?.map(\.title) == ["a", "b"])
        try await store.close()
    }

    /// NFR-19 / NFR-04: summaries (one-shot and observed) never select representation
    /// bytes, search text or OCR text.
    @Test func testSummariesExcludeBlobColumns() async throws {
        let store = try HistoryStore.inMemory()
        var clip = Fixtures.text(String(repeating: "long text ", count: 1000), extraTypes: [PasteboardType.rtf])
        clip.thumbnailPNG = Data([1, 2, 3])
        try await store.record(clip, policy: Fixtures.policy200)
        try await store.writer.write { database in
            try database.execute(sql: "UPDATE item SET ocrText = 'ocr words'")
        }
        for forbidden in ["searchText", "ocrText", "inlineData", "blobName", "representation", "*"] {
            #expect(!SummaryQuery.columns.contains(forbidden))
        }

        let statements = OSAllocatedUnfairLock<[String]>(initialState: [])
        try await store.writer.write { database in
            database.trace { event in
                let sql = String(describing: event)
                statements.withLock { $0.append(sql) }
            }
        }
        let summaries = try await store.summaries(sort: .copyCount)
        var changes = store.summaryChanges(sort: .lastCopied).makeAsyncIterator()
        let observed = try await changes.next()
        #expect(observed == summaries)
        #expect(summaries.first?.thumbnailPNG == Data([1, 2, 3]))

        let sql = statements.withLock { $0 }.filter { $0.contains("FROM item") }
        #expect(!sql.isEmpty)
        for statement in sql {
            #expect(!statement.contains("searchText") && !statement.contains("ocrText"), "\(statement)")
            #expect(!statement.contains("representation") && !statement.contains("inlineData"), "\(statement)")
        }
    }

    @Test func testSummaryAtPositionIsUnpinnedFirst() async throws {
        let store = try HistoryStore.inMemory()
        let pins = try await Fixtures.recordTexts(store, count: 2, prefix: "pin", start: 100)
        try await Fixtures.pin(store, pins)
        try await store.record(Fixtures.text("a", at: 1), policy: Fixtures.policy200)
        try await store.record(Fixtures.text("b", at: 2), policy: Fixtures.policy200)
        try await store.record(Fixtures.text("c", at: 3), policy: Fixtures.policy200)

        // F-60 AC1: history ["c","b","a"], position 2 → "b"; pins follow the unpinned group.
        #expect(try await store.summary(at: 1, sort: .lastCopied)?.title == "c")
        #expect(try await store.summary(at: 2, sort: .lastCopied)?.title == "b")
        #expect(try await store.summary(at: 3, sort: .lastCopied)?.title == "a")
        #expect(try await store.summary(at: 4, sort: .lastCopied)?.title == "pin0")
        #expect(try await store.summary(at: 5, sort: .lastCopied)?.title == "pin1")
        #expect(try await store.summary(at: 6, sort: .lastCopied) == nil)
        #expect(try await store.summary(at: 0, sort: .lastCopied) == nil)
        #expect(try await store.summary(at: 1, sort: .firstCopied)?.title == "a")
    }

    @Test func testDatabaseSizeBytes() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        let empty = try await store.databaseSizeBytes()
        #expect(empty > 0)
        try await store.record(Fixtures.data(Data(repeating: 1, count: 1_000_000)), policy: Fixtures.policy200)
        #expect(try await store.databaseSizeBytes() >= empty + 1_000_000)
        try await store.close()

        let memory = try HistoryStore.inMemory()
        #expect(try await memory.databaseSizeBytes() > 0)
    }
}

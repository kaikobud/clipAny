import ClipShared
import ClipTestSupport
import Foundation
import GRDB
import os
import Testing
@testable import ClipHistory

struct HistoryStoreRecordTests {
    @Test func testInsertsNewText() async throws {
        let store = try HistoryStore.inMemory()
        let source = AppIdentity(bundleID: "com.apple.TextEdit", name: "TextEdit")
        let outcome = try await store.record(Fixtures.text("hello world", at: 1, source: source), policy: Fixtures.policy200)
        guard case let .inserted(id, evicted) = outcome else {
            Issue.record("expected an insert, got \(outcome)")
            return
        }
        #expect(evicted.isEmpty)

        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.count == 1)
        let summary = try #require(summaries.first)
        #expect(summary.id == id)
        #expect(summary.kind == .text)
        #expect(summary.title == "hello world")
        #expect(summary.copyCount == 1)
        #expect(summary.firstCopiedAt == Fixtures.time(1))
        #expect(summary.lastCopiedAt == Fixtures.time(1))
        #expect(summary.source == source)
        #expect(summary.byteSize == 11)
        #expect(!summary.isPinned && summary.pinKey == nil && summary.pinOrder == nil)
        #expect(!summary.isProtected && summary.collection == .history && summary.expiresAt == nil)
        #expect(try await Fixtures.representationCount(store, item: id) == 1)
    }

    @Test func testDeduplicatesIdenticalText() async throws {
        let store = try HistoryStore.inMemory()
        let first = try await store.record(Fixtures.text("x", at: 1), policy: Fixtures.policy200)
        let second = try await store.record(Fixtures.text("x", at: 2), policy: Fixtures.policy200)
        #expect(second == .merged(first.id, evicted: []))
        #expect(try await Fixtures.itemCount(store) == 1)
        #expect(try await Fixtures.representationCount(store) == 1)
        // Not trimmed: "x\n" is a different item.
        let third = try await store.record(Fixtures.text("x\n", at: 3), policy: Fixtures.policy200)
        #expect(third.id != first.id)
    }

    /// F-37 AC1: "x" is item 5; copying it again makes it item 1 with copy count 2.
    @Test func testMergeIncrementsCopyCountAndMovesToTop() async throws {
        let store = try HistoryStore.inMemory()
        let original = AppIdentity(bundleID: "com.apple.Safari", name: "Safari")
        try await store.record(Fixtures.text("x", at: 0, source: original), policy: Fixtures.policy200)
        try await Fixtures.recordTexts(store, count: 4, start: 1)
        #expect(try await Fixtures.titles(store) == ["item3", "item2", "item1", "item0", "x"])

        // The new copy has no source: the original source stays.
        let outcome = try await store.record(Fixtures.text("x", at: 10), policy: Fixtures.policy200)
        guard case .merged = outcome else {
            Issue.record("expected a merge, got \(outcome)")
            return
        }
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.map(\.title) == ["x", "item3", "item2", "item1", "item0"])
        let top = try #require(summaries.first)
        #expect(top.copyCount == 2)
        #expect(top.firstCopiedAt == Fixtures.time(0))
        #expect(top.lastCopiedAt == Fixtures.time(10))
        #expect(top.source == original)

        // A non-nil source replaces it.
        let notes = AppIdentity(bundleID: "com.apple.Notes", name: "Notes")
        try await store.record(Fixtures.text("x", at: 11, source: notes), policy: Fixtures.policy200)
        #expect(try await store.summaries(sort: .lastCopied).first?.source == notes)
        #expect(try await store.summaries(sort: .copyCount).first?.copyCount == 3)
    }

    /// EC-12: keep the richest representation set.
    @Test func testMergeKeepsRicherRepresentationSet() async throws {
        let store = try HistoryStore.inMemory()
        let id = try await store.record(Fixtures.text("link", at: 0), policy: Fixtures.policy200).id
        #expect(try await Fixtures.representationCount(store, item: id) == 1)

        try await store.record(
            Fixtures.text("link", at: 1, extraTypes: [PasteboardType.html, PasteboardType.url]),
            policy: Fixtures.policy200
        )
        #expect(try await Fixtures.representationCount(store, item: id) == 3)
        let richTypes = try await store.writer.read { database in
            try String.fetchAll(
                database,
                sql: "SELECT type FROM representation WHERE itemId = ? ORDER BY ordinal",
                arguments: [id.rawValue]
            )
        }
        #expect(richTypes == [PasteboardType.plainText, PasteboardType.html, PasteboardType.url])

        // A poorer set later doesn't replace it.
        try await store.record(Fixtures.text("link", at: 2, extraTypes: [PasteboardType.rtf]), policy: Fixtures.policy200)
        #expect(try await Fixtures.representationCount(store, item: id) == 3)
        #expect(try await Fixtures.itemCount(store) == 1)
        #expect(try await store.summaries(sort: .lastCopied).first?.copyCount == 3)
    }

    /// F-35 AC1: size 200 with 200 items; a new copy keeps 200 and removes the oldest.
    @Test func testEvictsOldestWhenOverLimit() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 200)
        #expect(try await Fixtures.itemCount(store) == 200)

        let outcome = try await store.record(Fixtures.text("new", at: 1000), policy: Fixtures.policy200)
        #expect(outcome.evicted == [ids[0]])
        #expect(try await Fixtures.itemCount(store) == 200)
        let titles = try await Fixtures.titles(store)
        #expect(titles.first == "new")
        #expect(!titles.contains("item0"))
        #expect(titles.last == "item1")
        #expect(try await Fixtures.representationCount(store) == 200)
    }

    /// F-30 AC2: size 10, 10 unpinned and 3 pins; a new copy evicts the oldest unpinned only.
    @Test func testPinsNeverEvicted() async throws {
        let store = try HistoryStore.inMemory()
        let policy = RetentionPolicy(historyLimit: 10, sort: .lastCopied)
        let pins = try await Fixtures.recordTexts(store, count: 3, prefix: "pin", start: -100, policy: policy)
        try await Fixtures.pin(store, pins)
        let unpinned = try await Fixtures.recordTexts(store, count: 10, policy: policy)
        #expect(try await Fixtures.itemCount(store) == 13)

        let outcome = try await store.record(Fixtures.text("new", at: 100), policy: policy)
        #expect(outcome.evicted == [unpinned[0]])
        #expect(try await Fixtures.itemCount(store, pinned: true) == 3)
        #expect(try await Fixtures.itemCount(store, pinned: false) == 10)
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(Set(summaries.filter(\.isPinned).map(\.id)) == Set(pins))
    }

    /// EC-28: size 1, 5 pins, 20 copies.
    @Test func testSizeOneWithFivePinsTwentyCopiesNoCrash() async throws {
        let store = try HistoryStore.inMemory()
        let policy = RetentionPolicy(historyLimit: 1, sort: .lastCopied)
        let pins = try await Fixtures.recordTexts(store, count: 5, prefix: "pin", start: -100)
        try await Fixtures.pin(store, pins)
        for index in 0 ..< 20 {
            try await store.record(Fixtures.text("copy\(index)", at: Double(index)), policy: policy)
            #expect(try await Fixtures.itemCount(store, pinned: false) == 1)
            #expect(try await Fixtures.itemCount(store, pinned: true) == 5)
        }
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.map(\.title) == ["pin0", "pin1", "pin2", "pin3", "pin4", "copy19"])
        #expect(try await store.integrityCheck())
    }

    /// F-36 AC2: eviction removes the last item of the active sort.
    @Test func testEvictionFollowsActiveSort() async throws {
        // lastCopied: the smallest lastCopiedAt goes, even if it was copied first most recently.
        do {
            let store = try HistoryStore.inMemory()
            let policy = RetentionPolicy(historyLimit: 3, sort: .lastCopied)
            try await store.record(Fixtures.text("a", at: 1), policy: policy)
            try await store.record(Fixtures.text("b", at: 2), policy: policy)
            try await store.record(Fixtures.text("c", at: 3), policy: policy)
            try await store.record(Fixtures.text("a", at: 4), policy: policy) // a re-copied
            try await store.record(Fixtures.text("d", at: 5), policy: policy)
            #expect(try await Fixtures.titles(store, sort: .lastCopied) == ["d", "a", "c"])
        }
        // firstCopied: the list ascends, so its end is the largest firstCopiedAt (I-03).
        do {
            let store = try HistoryStore.inMemory()
            let policy = RetentionPolicy(historyLimit: 3, sort: .firstCopied)
            try await store.record(Fixtures.text("a", at: 1), policy: policy)
            try await store.record(Fixtures.text("b", at: 2), policy: policy)
            try await store.record(Fixtures.text("c", at: 3), policy: policy)
            let outcome = try await store.record(Fixtures.text("d", at: 4), policy: policy)
            #expect(try await Fixtures.titles(store, sort: .firstCopied) == ["a", "b", "d"])
            #expect(outcome.evicted.count == 1)
        }
        // copyCount: the smallest count goes; ties go by the oldest lastCopiedAt.
        do {
            let store = try HistoryStore.inMemory()
            let policy = RetentionPolicy(historyLimit: 3, sort: .copyCount)
            try await store.record(Fixtures.text("a", at: 1), policy: policy)
            try await store.record(Fixtures.text("a", at: 2), policy: policy)
            try await store.record(Fixtures.text("b", at: 3), policy: policy)
            try await store.record(Fixtures.text("c", at: 4), policy: policy)
            try await store.record(Fixtures.text("b", at: 5), policy: policy)
            try await store.record(Fixtures.text("d", at: 6), policy: policy) // c (1 copy, older than d) goes
            #expect(try await Fixtures.titles(store, sort: .copyCount) == ["b", "a", "d"])
        }
    }

    /// I-03: under "First copied" the new item is the literal end of the list, but it stays.
    @Test func testNewItemNeverEvicted() async throws {
        let store = try HistoryStore.inMemory()
        let policy = RetentionPolicy(historyLimit: 2, sort: .firstCopied)
        try await store.record(Fixtures.text("a", at: 1), policy: policy)
        let second = try await store.record(Fixtures.text("b", at: 2), policy: policy)
        let third = try await store.record(Fixtures.text("c", at: 3), policy: policy)
        #expect(third.evicted == [second.id])
        #expect(try await Fixtures.titles(store, sort: .firstCopied) == ["a", "c"])

        // Even at limit 1 the item just recorded survives, under every sort.
        for sort in ClipShared.SortOrder.allCases {
            let outcome = try await store.record(Fixtures.text("new-\(sort)", at: 10), policy: RetentionPolicy(historyLimit: 1, sort: sort))
            #expect(try await store.summaries(sort: sort).map(\.id) == [outcome.id])
        }
    }

    /// F-35 AC2: lowering the size from 200 to 50 leaves exactly 50 unpinned items.
    @Test func testApplyRetentionLowersTo50() async throws {
        let store = try HistoryStore.inMemory()
        let pins = try await Fixtures.recordTexts(store, count: 2, prefix: "pin", start: -50)
        try await Fixtures.pin(store, pins)
        let ids = try await Fixtures.recordTexts(store, count: 200)
        #expect(try await Fixtures.itemCount(store) == 202)

        let evicted = try await store.applyRetention(RetentionPolicy(historyLimit: 50, sort: .lastCopied))
        #expect(Set(evicted) == Set(ids.prefix(150)))
        #expect(try await Fixtures.itemCount(store, pinned: false) == 50)
        #expect(try await Fixtures.itemCount(store, pinned: true) == 2)
        #expect(try await Fixtures.representationCount(store) == 52)
        #expect(try await store.applyRetention(RetentionPolicy(historyLimit: 50, sort: .lastCopied)).isEmpty)
    }

    /// NFR-18: a failure anywhere in `record` rolls back the insert and the eviction.
    @Test func testRecordIsAtomicOnInjectedFailure() async throws {
        let failNext = FaultSwitch()
        let store = try HistoryStore.inMemory(clock: ManualClock()) { _ in
            if failNext.isOn {
                throw InjectedFault()
            }
        }
        let policy = RetentionPolicy(historyLimit: 3, sort: .lastCopied)
        try await Fixtures.recordTexts(store, count: 3, policy: policy)
        let before = try await store.summaries(sort: .lastCopied)

        // 1. Fails after the upsert and the eviction, inside the transaction.
        failNext.isOn = true
        await #expect(throws: InjectedFault.self) {
            try await store.record(Fixtures.text("new", at: 100), policy: policy)
        }
        #expect(try await store.summaries(sort: .lastCopied) == before)
        #expect(try await Fixtures.representationCount(store) == 3)

        // A merge is rolled back too.
        await #expect(throws: InjectedFault.self) {
            try await store.record(Fixtures.text("item0", at: 100), policy: policy)
        }
        #expect(try await store.summaries(sort: .lastCopied) == before)
        failNext.isOn = false

        // 2. A constraint failure half way (duplicate type in one pasteboard item).
        var broken = Fixtures.text("broken", at: 200)
        broken.representations.append(broken.representations[0])
        await #expect(throws: DatabaseError.self) {
            try await store.record(broken, policy: policy)
        }
        #expect(try await store.summaries(sort: .lastCopied) == before)
        #expect(try await store.integrityCheck())
    }

    /// EC-25 / I-02: clipAny's own re-copy moves the item up without counting a copy.
    @Test func testTouchUpdatesLastCopiedOnly() async throws {
        let store = try HistoryStore.inMemory()
        let source = AppIdentity(bundleID: "com.apple.TextEdit", name: "TextEdit")
        let beta = try await store.record(Fixtures.text("beta", at: 1, source: source), policy: Fixtures.policy200).id
        try await store.record(Fixtures.text("alpha", at: 2), policy: Fixtures.policy200)
        #expect(try await Fixtures.titles(store) == ["alpha", "beta"])

        try await store.touch(beta, at: Fixtures.time(3))
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.map(\.title) == ["beta", "alpha"])
        let touched = try #require(summaries.first)
        #expect(touched.copyCount == 1)
        #expect(touched.firstCopiedAt == Fixtures.time(1))
        #expect(touched.lastCopiedAt == Fixtures.time(3))
        #expect(touched.source == source)

        await #expect(throws: HistoryStoreError.notFound(ItemID(999))) {
            try await store.touch(ItemID(999), at: Fixtures.time(4))
        }
    }

    @Test func testSetOCRTextAndForget() async throws {
        let store = try HistoryStore.inMemory()
        let id = try await store.record(Fixtures.data(Data([1, 2, 3])), policy: Fixtures.policy200).id
        try await store.setOCRText("Invoice 2024", for: id)
        let ocr = try await store.writer.read { database in
            try String.fetchOne(database, sql: "SELECT ocrText FROM item WHERE id = ?", arguments: [id.rawValue])
        }
        #expect(ocr == "Invoice 2024")
        await #expect(throws: HistoryStoreError.notFound(ItemID(999))) {
            try await store.setOCRText("x", for: ItemID(999))
        }

        try await store.forget(id)
        #expect(try await Fixtures.itemCount(store) == 0)
        #expect(try await Fixtures.representationCount(store) == 0)
    }
}

/// A full disk (EC-34, NFR-18). The errors are injected; no real disk is filled.
extension HistoryStoreRecordTests {
    /// A store whose records fail with `error` while it is set.
    private static func store(failing error: OSAllocatedUnfairLock<DatabaseError?>) throws -> HistoryStore {
        try HistoryStore.inMemory(clock: ManualClock(), recordFaultHook: { _ in
            if let error = error.withLock({ $0 }) {
                throw error
            }
        })
    }

    @Test func testDiskFullFromDatabaseReported() async throws {
        let fault = OSAllocatedUnfairLock<DatabaseError?>(initialState: DatabaseError(resultCode: .SQLITE_FULL))
        let store = try Self.store(failing: fault)
        await #expect(throws: HistoryStoreError.diskFull) {
            try await store.record(Fixtures.text("lost"), policy: Fixtures.policy200)
        }
        #expect(HistoryStoreError.diskFull.isDiskFull)

        // Any other failure stays what it is.
        fault.withLock { $0 = DatabaseError(resultCode: .SQLITE_CONSTRAINT) }
        await #expect(throws: DatabaseError.self) {
            try await store.record(Fixtures.text("lost"), policy: Fixtures.policy200)
        }
        #expect(!HistoryStoreError.blobIO("x").isDiskFull)

        // Where else a full disk can come from, and what isn't one.
        func posix(_ code: Int32) -> NSError {
            NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
        #expect(DiskFull.isCause(of: posix(ENOSPC)))
        #expect(DiskFull.isCause(of: posix(EDQUOT)))
        #expect(!DiskFull.isCause(of: posix(EACCES)))
        #expect(DiskFull.isCause(of: CocoaError(.fileWriteOutOfSpace)))
        #expect(DiskFull.isCause(of: NSError(domain: NSCocoaErrorDomain, code: 512, userInfo: [NSUnderlyingErrorKey: posix(ENOSPC)])))
        let ioError = DatabaseError(resultCode: .SQLITE_IOERR)
        #expect(DiskFull.isCause(of: ioError, systemErrno: EDQUOT))
        #expect(!DiskFull.isCause(of: ioError, systemErrno: EIO))
    }

    /// The blob's bytes are partly on disk when the write fails: the temporary file is
    /// removed and no item exists.
    @Test(arguments: [ENOSPC, EDQUOT])
    func testDiskFullFromBlobWriteLeavesNoPartialItem(code: Int32) async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let blobs = BlobStore(directory: temp.url, writeFault: { code })
        let store = try HistoryStore.inMemory(clock: ManualClock(), blobs: blobs, recordFaultHook: nil)
        let large = String(repeating: "x", count: BlobStore.inlineLimit + 1)

        await #expect(throws: HistoryStoreError.diskFull) {
            try await store.record(Fixtures.text(large), policy: Fixtures.policy200)
        }

        #expect(try await blobs.storedNames().isEmpty)
        #expect(try await store.summaries(sort: .lastCopied).isEmpty)
    }

    /// Nothing is deleted to make room, and recording works again once there is room.
    @Test func testDiskFullKeepsExistingHistory() async throws {
        let fault = OSAllocatedUnfairLock<DatabaseError?>(initialState: nil)
        let store = try Self.store(failing: fault)
        let policy = RetentionPolicy(historyLimit: 2, sort: .lastCopied)
        for (offset, text) in ["one", "two"].enumerated() {
            _ = try await store.record(Fixtures.text(text, at: Double(offset)), policy: policy)
        }
        let before = try await store.summaries(sort: .lastCopied)

        fault.withLock { $0 = DatabaseError(resultCode: .SQLITE_FULL) }
        for text in ["three", "one"] {
            await #expect(throws: HistoryStoreError.diskFull) {
                try await store.record(Fixtures.text(text, at: 9), policy: policy)
            }
        }
        #expect(try await store.summaries(sort: .lastCopied) == before, "neither evicted nor merged")
        #expect(try await store.integrityCheck())

        fault.withLock { $0 = nil }
        _ = try await store.record(Fixtures.text("three", at: 10), policy: policy)
        #expect(try await store.summaries(sort: .lastCopied).map(\.title) == ["three", "two"])
    }
}

/// A flag the fault hook reads; set from the test.
final class FaultSwitch: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isOn: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}

import ClipShared
import ClipTestSupport
import Foundation
import GRDB
import Testing
@testable import ClipHistory

struct HistoryStorePinTests {
    /// F-26 AC1: pinning item 4 moves it into the pinned group (pins on top, F-27 default).
    @Test func testPinMovesToPinnedGroup() async throws {
        let store = try HistoryStore.inMemory()
        try await Fixtures.recordTexts(store, count: 5)
        let before = try await store.summaries(sort: .lastCopied)
        #expect(before.map(\.title) == ["item4", "item3", "item2", "item1", "item0"])
        let fourth = before[3]

        try await store.setPinned(true, for: fourth.id, key: nil)
        let after = try await store.summaries(sort: .lastCopied)
        #expect(after.map(\.title) == ["item1", "item4", "item3", "item2", "item0"])
        let pinned = try #require(after.first)
        #expect(pinned.isPinned)
        #expect(pinned.pinOrder == 0)
        #expect(pinned.pinKey == nil) // `setPinned` stores the key it is given; `pin` chooses one (T-057)

        // With a key, the key is stored.
        let key = try #require(PinKey(rawValue: "K"))
        try await store.setPinned(true, for: before[0].id, key: key)
        let withKey = try await store.summaries(sort: .lastCopied)
        #expect(withKey.prefix(2).map(\.title) == ["item1", "item4"])
        #expect(withKey[1].pinKey == key)
        #expect(withKey[1].pinOrder == 1)

        await #expect(throws: HistoryStoreError.notFound(ItemID(999))) {
            try await store.setPinned(true, for: ItemID(999), key: nil)
        }
    }

    /// F-26 AC2: unpinning returns the item to its sorted place in the list.
    @Test func testUnpinReturnsToList() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 4)
        let key = try #require(PinKey(rawValue: "."))
        try await store.setPinned(true, for: ids[1], key: key)
        #expect(try await Fixtures.titles(store) == ["item1", "item3", "item2", "item0"])

        try await store.setPinned(false, for: ids[1], key: nil)
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.map(\.title) == ["item3", "item2", "item1", "item0"])
        let unpinned = summaries[2]
        #expect(!unpinned.isPinned && unpinned.pinOrder == nil && unpinned.pinKey == nil)
        // Unpinned items count toward the limit again.
        #expect(try await store.applyRetention(RetentionPolicy(historyLimit: 3, sort: .lastCopied)) == [ids[0]])
    }

    @Test func testPinsOrderedByPinOrder() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 4) // item0 … item3
        // Pinned in the order C, A, B: the pin group follows pin order, not recency.
        for index in [2, 0, 1] {
            try await store.setPinned(true, for: ids[index], key: nil)
        }
        try await store.touch(ids[0], at: Fixtures.time(100))
        for sort in ClipShared.SortOrder.allCases {
            let summaries = try await store.summaries(sort: sort)
            #expect(summaries.prefix(3).map(\.title) == ["item2", "item0", "item1"], "\(sort)")
            #expect(summaries.prefix(3).map(\.pinOrder) == [0, 1, 2])
        }
        // Pinning an already pinned item keeps its place.
        try await store.setPinned(true, for: ids[2], key: nil)
        #expect(try await Fixtures.titles(store).prefix(3) == ["item2", "item0", "item1"])

        // F-29 AC3 (store side): moving a pin renumbers the pins.
        try await store.movePin(ids[1], to: 0)
        #expect(try await Fixtures.titles(store).prefix(3) == ["item1", "item2", "item0"])
        try await store.movePin(ids[1], to: 99)
        #expect(try await Fixtures.titles(store).prefix(3) == ["item2", "item0", "item1"])
        await #expect(throws: HistoryStoreError.notFound(ids[3])) { try await store.movePin(ids[3], to: 0) }
    }

    /// NFR-06: search documents carry at most the first 100,000 characters.
    @Test func testSearchDocumentsCapTextAt100k() async throws {
        let store = try HistoryStore.inMemory()
        let id = try await store.record(Fixtures.text("Invoice 2024", at: 1), policy: Fixtures.policy200).id
        let longText = String(repeating: "a", count: 99995) + "zebra" + String(repeating: "b", count: 50000)
        let longID = try await store.record(Fixtures.text("long", at: 2), policy: Fixtures.policy200).id
        // Stored past the cap on purpose (e.g. by an older build), to test the read side.
        try await store.writer.write { database in
            try database.execute(
                sql: "UPDATE item SET searchText = ?, ocrText = ? WHERE id = ?",
                arguments: [longText, longText, longID.rawValue]
            )
        }
        try await store.setCustomTitle("Billing", for: id)

        let documents = try await store.searchDocuments()
        #expect(documents.map(\.id) == [id, longID])
        let long = try #require(documents.last)
        #expect(long.text.count == 100_000)
        #expect(long.text.hasSuffix("zebra"))
        #expect(long.ocrText?.count == 100_000)
        let invoice = try #require(documents.first)
        #expect(invoice.title == "Billing")
        #expect(invoice.text == "Invoice 2024")
        #expect(invoice.ocrText == nil)

        // The write side caps too.
        let capped = try await store.record(Fixtures.text(longText, at: 3), policy: Fixtures.policy200).id
        #expect(try await store.searchDocuments().first { $0.id == capped }?.text.count == 100_000)
    }

    @Test func testSetPinKeyMovesKeyAndCustomTitle() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 3)
        let key = try #require(PinKey(rawValue: "K"))
        try await store.setPinned(true, for: ids[0], key: key)
        try await store.setPinned(true, for: ids[1], key: nil)

        try await store.setPinKey(key, for: ids[1])
        let pins = try await store.summaries(sort: .lastCopied).filter(\.isPinned)
        #expect(pins.map(\.pinKey) == [nil, key])
        try await store.setPinKey(nil, for: ids[1])
        #expect(try await store.summaries(sort: .lastCopied).allSatisfy { $0.pinKey == nil })
        await #expect(throws: HistoryStoreError.notFound(ids[2])) { try await store.setPinKey(key, for: ids[2]) }

        try await store.setCustomTitle("  Home address ", for: ids[0])
        var first = try #require(try await store.summaries(sort: .lastCopied).first)
        #expect(first.customTitle == "Home address")
        #expect(first.displayTitle == "Home address")
        #expect(first.title == "item0")
        try await store.setCustomTitle("   ", for: ids[0])
        first = try #require(try await store.summaries(sort: .lastCopied).first)
        #expect(first.customTitle == nil)
    }

    /// F-28, I-07: a pin's key is unique. `pin` never hands out a key in use (also for
    /// pins made at the same time), keeps an existing pin's key (keys are permanent),
    /// and the unique partial index refuses a duplicate written any other way.
    @Test func testPinKeyUniqueness() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 12)
        let keyK = try #require(PinKey(rawValue: "K"))
        try await store.setPinned(true, for: ids[0], key: keyK)

        // Eleven pins at once, each choosing "the first free key": still all different.
        let first = PinKeyAssigner { _ in 0 }
        let keys = try await withThrowingTaskGroup(of: PinKey?.self) { group in
            for id in ids.dropFirst() {
                group.addTask { try await store.pin(id, assigner: first) }
            }
            return try await group.reduce(into: [PinKey?]()) { $0.append($1) }
        }
        let assigned = keys.compactMap(\.self)
        #expect(assigned.count == 11)
        #expect(Set(assigned).count == 11)
        #expect(!assigned.contains(keyK))
        let pins = try await store.summaries(sort: .lastCopied).filter(\.isPinned)
        #expect(pins.count == 12)
        #expect(Set(pins.compactMap(\.pinKey)).count == 12)

        // Pinning again keeps the key; the pin order doesn't change either.
        let again = try await store.pin(ids[0], assigner: PinKeyAssigner { $0 - 1 })
        #expect(again == keyK)
        #expect(try await store.summaries(sort: .lastCopied).filter(\.isPinned).map(\.id) == pins.map(\.id))

        // The schema refuses a second pin with the same key.
        await #expect(throws: (any Error).self) {
            try await store.writer.write { database in
                try database.execute(sql: "UPDATE item SET pinKey = ? WHERE id = ?", arguments: [keyK.rawValue, ids[1].rawValue])
            }
        }
        // Moving a key with setPinKey takes it from its old pin.
        try await store.setPinKey(keyK, for: ids[1])
        let moved = try await store.summaries(sort: .lastCopied).filter { $0.pinKey == keyK }
        #expect(moved.map(\.id) == [ids[1]])
        await #expect(throws: HistoryStoreError.notFound(ItemID(999))) { try await store.pin(ItemID(999)) }
    }

    @Test func testReplaceTextAndInsertManualText() async throws {
        let store = try HistoryStore.inMemory()
        let rich = try await store.record(Fixtures.text("old", at: 1, extraTypes: [PasteboardType.rtf]), policy: Fixtures.policy200).id
        let other = try await store.record(Fixtures.text("taken", at: 2), policy: Fixtures.policy200).id

        try await store.replaceText("New text", for: rich)
        let content = try await store.content(for: rich)
        #expect(content.representations.map(\.type) == [PasteboardType.plainText])
        #expect(content.plainText == "New text")
        #expect(try await store.summaries(sort: .lastCopied).first { $0.id == rich }?.title == "New text")
        await #expect(throws: HistoryStoreError.duplicateContent(other)) { try await store.replaceText("taken", for: rich) }
        await #expect(throws: HistoryStoreError.notFound(ItemID(999))) { try await store.replaceText("x", for: ItemID(999)) }

        // F-50 AC2: the flag follows the edited text.
        func hasMoreLines(_ id: ItemID) async throws -> Bool {
            try await store.summaries(sort: .lastCopied).contains { $0.id == id && $0.hasMoreLines }
        }
        try await store.replaceText("two\nlines", for: rich)
        #expect(try await hasMoreLines(rich))
        try await store.replaceText("one line", for: rich)
        #expect(try await !hasMoreLines(rich))
        let typed = try await store.insertManualText("typed\ntext", at: Fixtures.time(5))
        #expect(try await hasMoreLines(typed))

        let note = try await store.insertManualText("new note", at: Fixtures.time(10))
        #expect(try await Fixtures.titles(store).first == "new note")
        #expect(try await store.insertManualText("new note", at: Fixtures.time(11)) == note)
        #expect(try await store.summaries(sort: .lastCopied).first?.copyCount == 2)
    }

    /// F-58: the popup's typed item takes the record path: inserted as item 1 with
    /// its colour code, merged into an identical item, the size limit evicting the
    /// oldest unpinned item but never the new one, and text over the inline limit
    /// stored in a blob.
    @Test func testManualTextWithPolicyUsesRecordPath() async throws {
        let store = try HistoryStore.inMemory()
        try await Fixtures.recordTexts(store, count: 3)
        let limit = RetentionPolicy(historyLimit: 3, sort: .lastCopied)

        let outcome = try await store.insertManualText("#ff8800", at: Fixtures.time(100), policy: limit)
        guard case let .inserted(id, evicted) = outcome else {
            Issue.record("expected an insert, got \(outcome)")
            return
        }
        #expect(evicted.count == 1)
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.count == 3)
        #expect(summaries.first?.id == id)
        #expect(summaries.first?.colorHex == "#FF8800")
        #expect(!summaries.map(\.id).contains(evicted[0]))

        let again = try await store.insertManualText("#ff8800", at: Fixtures.time(101), policy: limit)
        #expect(again == .merged(id, evicted: []))
        #expect(try await store.summaries(sort: .lastCopied).first?.copyCount == 2)

        // A limit of 1 never evicts the item just added.
        let only = try await store.insertManualText(
            "solo",
            at: Fixtures.time(102),
            policy: RetentionPolicy(historyLimit: 1, sort: .copyCount)
        )
        #expect(try await store.summaries(sort: .lastCopied).map(\.id) == [only.id])

        let long = String(repeating: "long text ", count: 10000)
        let blobbed = try await store.insertManualText(long, at: Fixtures.time(103), policy: Fixtures.policy200)
        #expect(try await store.content(for: blobbed.id).plainText == long)
        let documents = try await store.searchDocuments()
        #expect(documents.first { $0.id == blobbed.id }?.text.count == min(long.count, NewClip.searchTextLimit))
    }
}

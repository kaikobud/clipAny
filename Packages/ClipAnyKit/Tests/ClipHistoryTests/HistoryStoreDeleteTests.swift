import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipHistory

struct HistoryStoreDeleteTests {
    @Test func testDeleteRemovesItemAndRepresentations() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try HistoryStore.inMemory(blobDirectory: temp.paths.blobsDirectory)
        let ids = try await Fixtures.recordTexts(store, count: 3)
        let image = try await store.record(
            Fixtures.data(Data(repeating: 1, count: BlobStore.inlineLimit + 1), at: 10),
            policy: Fixtures.policy200
        ).id
        #expect(try await store.blobs.storedNames().count == 1)

        try await store.delete([ids[1], image, ItemID(999)])
        #expect(try await Fixtures.titles(store) == ["item2", "item0"])
        #expect(try await Fixtures.representationCount(store) == 2)
        #expect(try await Fixtures.representationCount(store, item: ids[1]) == 0)
        #expect(try await store.blobs.storedNames().isEmpty)
        await #expect(throws: HistoryStoreError.notFound(ids[1])) { _ = try await store.content(for: ids[1]) }

        try await store.delete([])
        #expect(try await Fixtures.itemCount(store) == 2)
    }

    /// F-43 AC1 / F-30 AC1: Clear keeps the pins.
    @Test func testClearUnpinnedKeepsPins() async throws {
        let store = try HistoryStore.inMemory()
        let pins = try await Fixtures.recordTexts(store, count: 3, prefix: "pin")
        try await Fixtures.pin(store, pins)
        try await Fixtures.recordTexts(store, count: 10, start: 10)

        let removed = try await store.clear(.unpinned)
        #expect(removed == 10)
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.map(\.id) == pins)
        let allPinned = summaries.allSatisfy(\.isPinned)
        #expect(allPinned)
        #expect(try await Fixtures.representationCount(store) == 3)
    }

    /// F-43 AC2: Clear all removes everything, pins included, and every blob.
    @Test func testClearAllRemovesEverything() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try HistoryStore.inMemory(blobDirectory: temp.paths.blobsDirectory)
        let pins = try await Fixtures.recordTexts(store, count: 3, prefix: "pin")
        try await Fixtures.pin(store, pins)
        try await Fixtures.recordTexts(store, count: 10, start: 10)
        try await store.record(Fixtures.data(Data(repeating: 2, count: BlobStore.inlineLimit + 1), at: 50), policy: Fixtures.policy200)
        // An orphan blob, as left by a crash, goes too.
        let orphan = temp.paths.blobsDirectory.appendingPathComponent("\(UUID().uuidString).bin")
        try Data("orphan".utf8).write(to: orphan)

        let removed = try await store.clear(.all)
        #expect(removed == 14)
        #expect(try await Fixtures.itemCount(store) == 0)
        #expect(try await Fixtures.representationCount(store) == 0)
        #expect(try await store.blobs.storedNames().isEmpty)
        #expect(try await store.clear(.all) == 0)
    }

    /// v2 (T-091): "Clear" spares pins, protected items and snippets; "Clear all" spares
    /// only snippets (F-67 AC2, F-64 AC1).
    @Test func testClearScopesWithProtectedAndSnippets() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: 5)
        try await Fixtures.pin(store, [ids[0]])
        try await Fixtures.protect(store, [ids[1]])
        try await Fixtures.makeSnippets(store, [ids[2]])

        #expect(try await store.clear(.unpinned) == 2)
        #expect(try await Set(store.summaries(sort: .lastCopied).map(\.id)) == Set(ids[0 ... 2]))
        #expect(try await store.clear(.all) == 2)
        #expect(try await store.summaries(sort: .lastCopied).map(\.id) == [ids[2]])
    }
}

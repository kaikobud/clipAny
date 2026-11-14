import ClipShared
import ClipTestSupport
import Foundation
import GRDB
import os
import Testing
@testable import ClipHistory

struct HistoryStoreContentTests {
    private func blobColumns(_ store: HistoryStore, item: ItemID) async throws -> [(inline: Data?, blob: String?)] {
        try await store.writer.read { database in
            try Row.fetchAll(
                database,
                sql: "SELECT inlineData, blobName FROM representation WHERE itemId = ? ORDER BY pbIndex, ordinal",
                arguments: [item.rawValue]
            ).map { (inline: $0["inlineData"], blob: $0["blobName"]) }
        }
    }

    @Test func testLargeRepresentationStoredAsBlob() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try HistoryStore.inMemory(blobDirectory: temp.paths.blobsDirectory)
        let image = Data((0 ..< (BlobStore.inlineLimit + 1)).map { UInt8($0 % 253) })
        var clip = Fixtures.data(image)
        clip.thumbnailPNG = Data([0x89, 0x50, 0x4E, 0x47])
        clip.pixelSize = PixelSize(width: 1920, height: 1080)
        let id = try await store.record(clip, policy: Fixtures.policy200).id

        let columns = try await blobColumns(store, item: id)
        #expect(columns.count == 1)
        #expect(columns.first?.inline == nil)
        let blobName = try #require(columns.first?.blob)
        #expect(try await store.blobs.storedNames() == [blobName])
        #expect(try await store.content(for: id).representations.first?.data == image)

        // The thumbnail and pixel size are stored inline on the item (F-04).
        let summary = try #require(try await store.summaries(sort: .lastCopied).first)
        #expect(summary.thumbnailPNG == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(summary.pixelSize == PixelSize(width: 1920, height: 1080))
        #expect(summary.byteSize == Int64(image.count))
    }

    @Test func testSmallRepresentationInline() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try HistoryStore.inMemory(blobDirectory: temp.paths.blobsDirectory)
        let exactlyAtLimit = Data(repeating: 7, count: BlobStore.inlineLimit)
        let id = try await store.record(Fixtures.data(exactlyAtLimit), policy: Fixtures.policy200).id

        let columns = try await blobColumns(store, item: id)
        #expect(columns.first?.inline == exactlyAtLimit)
        #expect(columns.first?.blob == nil)
        #expect(try await store.blobs.storedNames().isEmpty)
        #expect(try await store.content(for: id).representations.first?.data == exactlyAtLimit)
    }

    /// F-03 lazy / NFR-19: the list query never reads representations or search text.
    @Test func testContentLoadsLazilyNotInSummaries() async throws {
        let store = try HistoryStore.inMemory()
        let id = try await store.record(
            Fixtures.text("lazy", extraTypes: [PasteboardType.html]),
            policy: Fixtures.policy200
        ).id
        let statements = OSAllocatedUnfairLock<[String]>(initialState: [])
        // The in-memory queue has one connection, so the trace sees every statement.
        try await store.writer.write { database in
            database.trace { event in
                let sql = String(describing: event)
                statements.withLock { $0.append(sql) }
            }
        }

        _ = try await store.summaries(sort: .lastCopied)
        let listSQL = statements.withLock { $0 }
        #expect(!listSQL.isEmpty)
        for sql in listSQL {
            #expect(!sql.contains("representation"), "list query touched representations: \(sql)")
            #expect(!sql.contains("searchText") && !sql.contains("ocrText") && !sql.contains("*"), "\(sql)")
        }

        statements.withLock { $0.removeAll() }
        let content = try await store.content(for: id)
        #expect(statements.withLock { $0 }.contains { $0.contains("representation") })
        #expect(content.kind == .richText)
        #expect(content.representations.map(\.type) == [PasteboardType.plainText, PasteboardType.html])
        #expect(content.plainText == "lazy")

        await #expect(throws: HistoryStoreError.notFound(ItemID(999))) {
            _ = try await store.content(for: ItemID(999))
        }
    }

    @Test func testFailedTransactionScrubsWrittenBlob() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try HistoryStore.inMemory(blobDirectory: temp.paths.blobsDirectory)
        let large = Data(String(repeating: "ZZ-SECRET-123 ", count: 30000).utf8)
        var broken = Fixtures.data(large)
        // A duplicate (pasteboard item, type) violates UNIQUE after the blob is written.
        broken.representations.append(broken.representations[0])

        await #expect(throws: DatabaseError.self) {
            try await store.record(broken, policy: Fixtures.policy200)
        }
        #expect(try await Fixtures.itemCount(store) == 0)
        #expect(try await store.blobs.storedNames().isEmpty)
        #expect(try temp.filesContaining(Data("ZZ-SECRET-123".utf8)).isEmpty)
    }

    @Test func testMergeWithoutReplacementScrubsUnusedBlob() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try HistoryStore.inMemory(blobDirectory: temp.paths.blobsDirectory)
        let image = Data(repeating: 3, count: BlobStore.inlineLimit * 2)
        let first = try await store.record(Fixtures.data(image, at: 1), policy: Fixtures.policy200)
        let stored = try await store.blobs.storedNames()
        #expect(stored.count == 1)

        // The same image again: a merge that keeps the existing (equally rich) set.
        let second = try await store.record(Fixtures.data(image, at: 2), policy: Fixtures.policy200)
        #expect(second == .merged(first.id, evicted: []))
        #expect(try await store.blobs.storedNames() == stored)

        // Eviction scrubs the evicted item's blob.
        try await store.record(Fixtures.text("next", at: 3), policy: RetentionPolicy(historyLimit: 1, sort: .lastCopied))
        #expect(try await store.blobs.storedNames().isEmpty)
    }

    /// EC-03 / F-05: three files in one item keep their pasteboard item index.
    @Test func testMultiFileRepresentationsKeepItemIndex() async throws {
        let store = try HistoryStore.inMemory()
        let urls = ["/tmp/a.txt", "/tmp/b.txt", "/tmp/c.txt"].map { URL(fileURLWithPath: $0) }
        var representations: [Representation] = []
        for (index, url) in urls.enumerated() {
            representations.append(Representation(pasteboardItemIndex: index, type: PasteboardType.fileURL, data: url.dataRepresentation))
            representations.append(Representation(
                pasteboardItemIndex: index,
                type: PasteboardType.plainText,
                data: Data(url.lastPathComponent.utf8)
            ))
        }
        let clip = NewClip(
            kind: .file,
            title: "a.txt",
            searchText: "a.txt b.txt c.txt",
            contentHash: .files(urls),
            representations: representations,
            fileCount: 3,
            capturedAt: Fixtures.time(0)
        )
        let id = try await store.record(clip, policy: Fixtures.policy200).id

        let content = try await store.content(for: id)
        #expect(content.representations == representations)
        #expect(content.representations.map(\.pasteboardItemIndex) == [0, 0, 1, 1, 2, 2])
        #expect(content.fileURLs == urls)
        #expect(try await store.summaries(sort: .lastCopied).first?.fileCount == 3)
        let ordinals = try await store.writer.read { database in
            try Int.fetchAll(database, sql: "SELECT ordinal FROM representation ORDER BY pbIndex, ordinal")
        }
        #expect(ordinals == [0, 1, 0, 1, 0, 1])
    }

    /// Orphans left by a crash (a temp file, an unreferenced blob) are swept at open.
    @Test func testOpenSweepsOrphanBlobs() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        let image = Data(repeating: 9, count: BlobStore.inlineLimit + 10)
        try await store.record(Fixtures.data(image), policy: Fixtures.policy200)
        let referenced = try await store.blobs.storedNames()
        try await store.close()

        let orphan = temp.paths.blobsDirectory.appendingPathComponent("\(UUID().uuidString).bin")
        let leftover = temp.paths.blobsDirectory.appendingPathComponent(".tmp-\(UUID().uuidString)")
        try Data("orphan".utf8).write(to: orphan)
        try Data("partial".utf8).write(to: leftover)

        let reopened = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        #expect(try await reopened.blobs.storedNames() == referenced)
        try await reopened.close()
    }
}

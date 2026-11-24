import ClipShared
import ClipTestSupport
import Foundation
import GRDB
import Testing
@testable import ClipHistory

/// F-65 AC1 / NFR-13 / EC-24: after delete, eviction or clear and `close()`, no file
/// in the data directory contains the secret (a `grep -a` over every file).
struct SecureDeletionTests {
    private static let secret = "ZZ-SECRET-123"
    private static let needle = Data(secret.utf8)

    /// Opens an on-disk store with some neighbours around the secret, so its pages
    /// are shared with content that stays.
    private func makeStore(_ temp: TempDataDirectory, clock: ManualClock = ManualClock()) async throws -> HistoryStore {
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: clock)
        try await Fixtures.recordTexts(store, count: 5, prefix: "neighbour-before-")
        return store
    }

    private func secretClip(at seconds: Double = 100) -> NewClip {
        Fixtures.text("password: \(Self.secret)", at: seconds, extraTypes: [PasteboardType.html])
    }

    @Test func testDeletedStringNotFoundInAnyFile() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let id = try await store.record(secretClip(), policy: Fixtures.policy200).id
        try await Fixtures.recordTexts(store, count: 5, prefix: "neighbour-after-", start: 200)
        // The probe works: before the delete the secret is on disk.
        #expect(try !temp.filesContaining(Self.needle).isEmpty)

        try await store.delete([id])
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
        #expect(try await Self.reopenedTitles(temp).count == 10)
    }

    /// F-18: an image's OCR text is scrubbed with the image (NFR-13); before that,
    /// `content(for:)` carries it (for the preview's "Copy text").
    @Test func testDeletedOCRTextNotFoundInAnyFile() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let id = try await store.record(Fixtures.data(Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]), at: 100), policy: Fixtures.policy200).id
        try await store.setOCRText("Quarterly Report \(Self.secret)", for: id)
        #expect(try await store.content(for: id).ocrText == "Quarterly Report \(Self.secret)")
        #expect(try await store.searchDocuments().first { $0.id == id }?.ocrText == "Quarterly Report \(Self.secret)")
        #expect(try !temp.filesContaining(Self.needle).isEmpty)

        try await store.delete([id])
        await #expect(throws: HistoryStoreError.notFound(id)) { try await store.setOCRText("late", for: id) }
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
    }

    @Test func testEvictedStringNotFoundInAnyFile() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let policy = RetentionPolicy(historyLimit: 6, sort: .lastCopied)
        let id = try await store.record(secretClip(at: -1), policy: policy).id
        #expect(try !temp.filesContaining(Self.needle).isEmpty)

        // The secret is the oldest item, so the next copy evicts it.
        let outcome = try await store.record(Fixtures.text("newest", at: 300), policy: policy)
        #expect(outcome.evicted == [id])
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
    }

    @Test func testClearedStringNotFoundInAnyFile() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let pin = try await store.record(Fixtures.text("pinned keeper", at: 50), policy: Fixtures.policy200).id
        try await Fixtures.pin(store, [pin])
        try await store.record(secretClip(), policy: Fixtures.policy200)
        #expect(try !temp.filesContaining(Self.needle).isEmpty)

        #expect(try await store.clear(.unpinned) == 6)
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
        #expect(try await Self.reopenedTitles(temp) == ["pinned keeper"])
    }

    /// The debounced checkpoint truncates the WAL 1 s (on the injected clock) after a delete.
    @Test func testWALTruncatedAfterDelete() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let clock = ManualClock()
        let store = try await makeStore(temp, clock: clock)
        let id = try await store.record(secretClip(), policy: Fixtures.policy200).id
        let other = try await store.record(Fixtures.text("other", at: 150), policy: Fixtures.policy200).id
        let wal = temp.paths.databaseURL.path + "-wal"

        try await store.delete([id])
        #expect(try Self.size(wal) > 0)
        await clock.waitForSleepers(1)

        clock.advance(by: .milliseconds(500))
        #expect(try Self.size(wal) > 0)

        // A second delete restarts the debounce: the first deadline (t = 1 s) no longer fires.
        try await store.delete([other])
        await clock.waitForSleepers(1)
        #expect(clock.sleeperCount == 1)
        clock.advance(by: .milliseconds(500))
        #expect(clock.sleeperCount == 1)
        #expect(try Self.size(wal) > 0)

        // One second after the last delete (t = 1.5 s) the WAL is truncated.
        clock.advance(by: .milliseconds(500))
        let checkpoints = try #require(store.checkpoints)
        await checkpoints.pending?.value
        #expect(clock.sleeperCount == 0)
        #expect(try Self.size(wal) == 0)
        #expect(try temp.filesContaining(Self.needle).isEmpty)
        try await store.close()
    }

    @Test func testDeletedBlobBytesNotFound() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let payload = Data(String(repeating: "\(Self.secret)/", count: 40000).utf8) // > 256 KB → blob
        let id = try await store.record(Fixtures.data(payload, title: "screenshot"), policy: Fixtures.policy200).id
        #expect(try await store.blobs.storedNames().count == 1)
        #expect(try !temp.filesContaining(Self.needle).isEmpty)

        try await store.delete([id])
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: temp.paths.blobsDirectory.path).isEmpty)
    }

    /// F-42: a forgotten secret (a password manager cleared the pasteboard) is in no file.
    @Test func testForgottenStringNotFoundInAnyFile() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let id = try await store.record(secretClip(), policy: Fixtures.policy200).id
        #expect(try !temp.filesContaining(Self.needle).isEmpty)

        try await store.forget(id)
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
        #expect(try await Self.reopenedTitles(temp).count == 5)
    }

    /// An image in two formats, both stored as blobs, with the marker in its thumbnail
    /// and its OCR text too.
    @Test func testDeletedImageBlobNotFound() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let bytes = Data(String(repeating: "\(Self.secret)#", count: 30000).utf8)
        let clip = NewClip(
            kind: .image,
            title: "screenshot",
            searchText: "",
            contentHash: .image(bytes),
            representations: [PasteboardType.png, PasteboardType.tiff].map {
                Representation(pasteboardItemIndex: 0, type: $0, data: bytes)
            },
            thumbnailPNG: Self.needle,
            pixelSize: PixelSize(width: 10, height: 10),
            capturedAt: Fixtures.time(100)
        )
        let id = try await store.record(clip, policy: Fixtures.policy200).id
        try await store.setOCRText("read: \(Self.secret)", for: id)
        #expect(try await store.blobs.storedNames().count == 2)
        #expect(try temp.filesContaining(Self.needle).count >= 3, "both blobs and the database")

        try await store.delete([id])
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: temp.paths.blobsDirectory.path).isEmpty)
    }

    /// F-35 AC2: a lowered limit removes items through the same path.
    @Test func testLoweredLimitScrubs() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let id = try await store.record(secretClip(at: -1), policy: Fixtures.policy200).id
        #expect(try !temp.filesContaining(Self.needle).isEmpty)
        #expect(try await store.applyRetention(RetentionPolicy(historyLimit: 5, sort: .lastCopied)) == [id])
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
    }

    /// F-29 AC2 and EC-12: text replaced by an edit, a replaced custom title, and a blob
    /// replaced by a richer copy of the same text.
    @Test func testReplacedContentNotFoundInAnyFile() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let edited = try await store.record(secretClip(), policy: Fixtures.policy200).id
        try await store.setCustomTitle("title \(Self.secret)", for: edited)
        let long = String(repeating: "\(Self.secret) ", count: 30000)
        let blob = try await store.record(Fixtures.text(long, at: 150), policy: Fixtures.policy200).id
        #expect(try await store.blobs.storedNames().count == 1)

        try await store.replaceText("harmless", for: edited)
        try await store.setCustomTitle("plain", for: edited)
        try await store.replaceText("also harmless", for: blob)
        try await store.close()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
        #expect(try await Set(Self.reopenedTitles(temp)).isSuperset(of: ["harmless", "also harmless"]))
    }

    /// Quitting while something still reads the history (the list or the search index
    /// being refreshed) waits for that read; otherwise SQLite refuses the checkpoint and
    /// the deleted content stays in the files.
    @Test func testCheckpointWaitsForARunningRead() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await makeStore(temp)
        let id = try await store.record(secretClip(), policy: Fixtures.policy200).id

        let reading = DispatchSemaphore(value: 0)
        let finish = DispatchSemaphore(value: 0)
        let read = Task {
            try await store.writer.read { database in
                let count = try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM item")
                reading.signal()
                finish.wait()
                return count
            }
        }
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                reading.wait()
                continuation.resume()
            }
        }
        try await store.delete([id])
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { finish.signal() }
        try await store.checkpointTruncate()
        #expect(try temp.filesContaining(Self.needle).isEmpty)
        #expect(try await read.value == 6)
        try await store.close()
    }

    @Test func testCloseCheckpointsImmediately() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let clock = ManualClock()
        let store = try await makeStore(temp, clock: clock)
        let id = try await store.record(secretClip(), policy: Fixtures.policy200).id
        try await store.delete([id])
        await clock.waitForSleepers(1)

        try await store.close() // no clock advance: close doesn't wait for the debounce
        #expect(clock.sleeperCount == 0)
        let wal = temp.paths.databaseURL.path + "-wal"
        #expect(try !FileManager.default.fileExists(atPath: wal) || Self.size(wal) == 0)
        #expect(try temp.filesContaining(Self.needle).isEmpty)
    }

    private static func size(_ path: String) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        return (attributes[.size] as? NSNumber)?.intValue ?? -1
    }

    private static func reopenedTitles(_ temp: TempDataDirectory) async throws -> [String] {
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        let titles = try await store.summaries(sort: .lastCopied).map(\.title)
        try await store.close()
        return titles
    }
}

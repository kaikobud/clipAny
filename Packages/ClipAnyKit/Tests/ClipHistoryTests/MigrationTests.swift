import ClipShared
import ClipTestSupport
import Foundation
import GRDB
import Testing
@testable import ClipHistory

/// Committed fixture databases open under the current migrations, with their data
/// intact (architecture §4.6, T-044). The fixtures are copied to a temporary
/// directory first: opening a store writes to its files.
struct MigrationTests {
    /// `Packages/ClipAnyKit/Tests/Fixtures/history-v1.sqlite`, built by
    /// `FixtureDatabaseBuilder` through ``testWriteV1Fixture()``.
    static let v1Fixture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // ClipHistoryTests
        .deletingLastPathComponent() // Tests
        .appendingPathComponent("Fixtures/history-v1.sqlite", isDirectory: false)

    @Test func testV1FixtureOpensAndListsItems() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        try FileManager.default.copyItem(at: Self.v1Fixture, to: temp.paths.databaseURL)
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())

        #expect(try await store.integrityCheck())
        let applied = try await store.writer.read { database in try DatabaseFactory.migrator().appliedIdentifiers(database) }
        #expect(applied == Set(Migrations.identifiers))

        // All 20 items: the 2 pins first in pin order with their keys, then the rest
        // newest first.
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.count == 20)
        #expect(summaries.prefix(2).map(\.id.rawValue) == FixtureDatabaseBuilder.pinnedIDs.map(Int64.init))
        #expect(summaries.prefix(2).map { $0.pinKey?.rawValue } == ["B", "C"])
        let unpinned = summaries.dropFirst(2)
        #expect(unpinned.allSatisfy { !$0.isPinned })
        #expect(unpinned.first?.id.rawValue == Int64(FixtureDatabaseBuilder.imageID))
        #expect(unpinned.map(\.lastCopiedAt) == unpinned.map(\.lastCopiedAt).sorted(by: >))
        let image = try #require(summaries.first { $0.id.rawValue == Int64(FixtureDatabaseBuilder.imageID) })
        #expect(image.kind == .image)
        #expect(image.title == "Screenshot 1920 × 1080")

        // Text content loads; the image whose blob file is missing fails cleanly.
        let content = try await store.content(for: ItemID(1))
        #expect(content.plainText == "Fixture item 1")
        await #expect(throws: HistoryStoreError.self) {
            _ = try await store.content(for: ItemID(Int64(FixtureDatabaseBuilder.imageID)))
        }

        // The v1 de-duplication key still matches: copying a fixture text again merges.
        let text = "Fixture item 5"
        let again = NewClip(
            kind: .text,
            title: text,
            searchText: text,
            contentHash: .text(text),
            representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data(text.utf8))],
            capturedAt: Date(timeIntervalSince1970: FixtureDatabaseBuilder.epoch + 3600)
        )
        let outcome = try await store.record(again, policy: RetentionPolicy(historyLimit: 200, sort: .lastCopied))
        guard case let .merged(id, _) = outcome else {
            Issue.record("expected a merge, got \(outcome)")
            return
        }
        #expect(id.rawValue == 5)
        #expect(try await store.summaries(sort: .lastCopied).count == 20)
        try await store.close()
    }

    /// The committed file is the builder's v1 database: same rows, the `v1_initial`
    /// migration only, a rollback journal (one self-contained file). Read-only.
    @Test func testV1FixtureMatchesBuilder() throws {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: Self.v1Fixture.path, configuration: configuration)
        defer { try? queue.close() }
        try queue.read { database in
            #expect(try String.fetchAll(database, sql: "SELECT identifier FROM grdb_migrations") == [Migrations.v1Initial])
            #expect(try String.fetchOne(database, sql: "PRAGMA journal_mode") == "delete")
            let rows = try Row.fetchAll(database, sql: "SELECT id, title, isPinned, pinKey, pinOrder FROM item ORDER BY id")
            let expected = FixtureDatabaseBuilder.items
            #expect(rows.count == expected.count)
            for (row, item) in zip(rows, expected) {
                #expect(row["id"] as Int == item.id)
                #expect(row["title"] as String == item.title)
                #expect(row["isPinned"] as Bool == item.isPinned)
                #expect(row["pinKey"] as String? == item.pinKey?.rawValue)
                #expect(row["pinOrder"] as Int? == item.pinOrder)
            }
            let blobs = try String.fetchAll(database, sql: "SELECT blobName FROM representation WHERE blobName IS NOT NULL")
            #expect(blobs == [FixtureDatabaseBuilder.missingBlobName])
        }
    }

    /// Regenerates the committed fixture. Runs only with `CLIPANY_WRITE_FIXTURES=1`:
    /// `CLIPANY_WRITE_FIXTURES=1 swift test --package-path Packages/ClipAnyKit --filter testWriteV1Fixture`.
    /// A released fixture is never regenerated: the next schema gets its own fixture.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLIPANY_WRITE_FIXTURES"] == "1"))
    func testWriteV1Fixture() throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let url = temp.url.appendingPathComponent("history-v1.sqlite")
        let queue = try DatabaseQueue(path: url.path)
        try DatabaseFactory.migrator().migrate(queue, upTo: Migrations.v1Initial)
        try queue.write { database in try database.execute(sql: FixtureDatabaseBuilder.insertSQL()) }
        try queue.vacuum()
        try queue.close()
        try FileManager.default.createDirectory(at: Self.v1Fixture.deletingLastPathComponent(), withIntermediateDirectories: true)
        _ = try? FileManager.default.removeItem(at: Self.v1Fixture)
        try FileManager.default.copyItem(at: url, to: Self.v1Fixture)
    }
}

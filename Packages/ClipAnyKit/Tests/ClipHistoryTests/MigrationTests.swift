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

    // MARK: Schema v2 (T-091, architecture §4.2)

    /// A copy of the v1 fixture, opened by the current store (which migrates it).
    private func migratedFixture(_ temp: TempDataDirectory) async throws -> HistoryStore {
        try FileManager.default.copyItem(at: Self.v1Fixture, to: temp.paths.databaseURL)
        return try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
    }

    /// The rows of a table by id, every value as an SQL literal.
    private static func dump(_ database: Database, _ table: String, _ columns: [String]) throws -> [String] {
        let values = columns.map { "quote(\($0))" }.joined(separator: " || '|' || ")
        return try String.fetchAll(database, sql: "SELECT \(values) FROM \(table) ORDER BY id")
    }

    /// Every v1 column of every row has the value it had, and the v1 indexes and the
    /// cascade are still there.
    @Test func testV1FixtureMigratesToV2PreservingData() async throws {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: Self.v1Fixture.path, configuration: configuration)
        let itemColumns = try await queue.read { database in try database.columns(in: "item").map(\.name) }
        let representationColumns = try await queue.read { database in try database.columns(in: "representation").map(\.name) }
        let itemsBefore = try await queue.read { database in try Self.dump(database, "item", itemColumns) }
        let representationsBefore = try await queue.read { database in try Self.dump(database, "representation", representationColumns) }
        let indexesBefore = try await queue.read { database in
            try String.fetchSet(database, sql: "SELECT name FROM sqlite_master WHERE type = 'index'")
        }
        try queue.close()
        #expect(itemsBefore.count == 20)

        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await migratedFixture(temp)
        try await store.writer.read { database in
            #expect(try DatabaseFactory.migrator().appliedIdentifiers(database) == [Migrations.v1Initial, Migrations.v2P2Extras])
            #expect(try Self.dump(database, "item", itemColumns) == itemsBefore)
            #expect(try Self.dump(database, "representation", representationColumns) == representationsBefore)
            let indexes = try String.fetchSet(database, sql: "SELECT name FROM sqlite_master WHERE type = 'index'")
            #expect(indexes.isSuperset(of: indexesBefore.union(["item_expiresAt", "item_evictable"])))
            #expect(try Row.fetchAll(database, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try Int.fetchOne(database, sql: "PRAGMA foreign_keys") == 1)
        }
        #expect(try await store.integrityCheck())

        // Deleting a migrated item still takes its representation with it.
        let before = try await Fixtures.representationCount(store)
        try await store.delete([ItemID(1)])
        #expect(try await Fixtures.representationCount(store) == before - 1)
        try await store.close()

        // Opening it again changes nothing more.
        let again = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        #expect(try await again.summaries(sort: .lastCopied).count == 19)
        try await again.close()
    }

    /// Existing rows get the v2 defaults; only the two collections are accepted.
    @Test func testV2DefaultsForExistingRows() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await migratedFixture(temp)
        let rows = try await store.writer.read { database in
            try Self.dump(database, "item", ["expiresAt", "isProtected", "collection", "hasMoreLines"])
        }
        #expect(rows == Array(repeating: "NULL|0|'history'|0", count: 20))
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.allSatisfy { !$0.isProtected && $0.collection == .history && $0.expiresAt == nil && !$0.hasMoreLines })

        // The values of a row reach its summary.
        try await store.writer.write { database in
            try database.execute(sql: "UPDATE item SET expiresAt = 1800000500, isProtected = 1, collection = 'snippet' WHERE id = 4")
        }
        let changed = try #require(try await store.summaries(sort: .lastCopied).first { $0.id == ItemID(4) })
        #expect(changed.expiresAt == Date(timeIntervalSince1970: 1_800_000_500))
        #expect(changed.isProtected)
        #expect(changed.collection == .snippet)

        await #expect(throws: DatabaseError.self) {
            try await store.writer.write { database in try database.execute(sql: "UPDATE item SET collection = 'other'") }
        }
        // Copying a migrated item again keeps its flags.
        _ = try await store.record(Fixtures.text("Fixture item 4", at: 9000), policy: Fixtures.policy200)
        let merged = try #require(try await store.summaries(sort: .lastCopied).first { $0.id == ItemID(4) })
        #expect(merged.copyCount == 2)
        #expect(merged.isProtected && merged.collection == .snippet && merged.expiresAt != nil)
        try await store.close()
    }

    /// F-65: every connection of a migrated database has `secure_delete` on, and a text
    /// deleted from it is in no file afterwards.
    @Test func testSecureDeleteStillOnAfterMigration() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await migratedFixture(temp)
        #expect(try await store.writer.write { database in try Int.fetchOne(database, sql: "PRAGMA secure_delete") } == 1)
        for _ in 0 ..< 8 {
            #expect(try await store.writer.read { database in try Int.fetchOne(database, sql: "PRAGMA secure_delete") } == 1)
        }
        let needle = Data("Fixture item 5".utf8)
        #expect(try !temp.filesContaining(needle).isEmpty, "the probe works")
        try await store.delete([ItemID(5)])
        try await store.close()
        #expect(try temp.filesContaining(needle).isEmpty)
    }

    /// F-50 AC2 for items copied before v2: the flag comes from the stored text. File
    /// lists are never multi-line items (their search text has one path per line).
    @Test func testV2MarksExistingMultiLineItems() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let queue = try DatabaseQueue(path: temp.paths.databaseURL.path, configuration: DatabaseFactory.configuration())
        try DatabaseFactory.migrator().migrate(queue, upTo: Migrations.v1Initial)
        let multiLine = [("text", "two\nlines"), ("text", "ends\n"), ("text", "\n\nstarts blank"), ("richText", "rich\r\ntext")]
        let others = [("text", "one line"), ("richText", "rich"), ("file", "/a/b\n/a/c"), ("text", "")]
        let texts = multiLine + others
        try await queue.write { database in
            for (index, (kind, text)) in texts.enumerated() {
                try database.execute(
                    sql: """
                    INSERT INTO item (id, kind, title, searchText, contentHash, firstCopiedAt, lastCopiedAt, byteSize)
                    VALUES (?, ?, ?, ?, ?, 1, 1, 1)
                    """,
                    arguments: [index + 1, kind, TitleSanitizer.title(from: text), text, Data([UInt8(index)])]
                )
            }
        }
        try queue.close()
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        let marked = try await store.summaries(sort: .lastCopied).filter(\.hasMoreLines).map(\.id.rawValue)
        #expect(Set(marked) == Set(1 ... Int64(multiLine.count)))
        try await store.close()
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

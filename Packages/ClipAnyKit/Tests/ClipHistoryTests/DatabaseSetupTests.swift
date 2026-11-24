import ClipShared
import ClipTestSupport
import Foundation
import GRDB
import Testing
@testable import ClipHistory

struct DatabaseSetupTests {
    @Test func testSecureDeleteIsOnForEveryConnection() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())

        let onWriter = try await store.writer.write { database in try Int.fetchOne(database, sql: "PRAGMA secure_delete") }
        #expect(onWriter == 1)

        // Concurrent reads that each hold their connection force the pool to open
        // several reader connections; every one must have secure_delete on.
        let pool = try #require(store.writer as? DatabasePool)
        let readers = try await withThrowingTaskGroup(of: (Int?, String).self) { group in
            for _ in 0 ..< 4 {
                group.addTask {
                    try await pool.read { database in
                        Thread.sleep(forTimeInterval: 0.1)
                        let value = try Int.fetchOne(database, sql: "PRAGMA secure_delete")
                        return (value, database.description)
                    }
                }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(readers.allSatisfy { $0.0 == 1 })
        #expect(Set(readers.map(\.1)).count > 1, "expected more than one reader connection: \(readers.map(\.1))")
        try await store.close()

        let memory = try HistoryStore.inMemory()
        #expect(try await memory.writer.read { database in try Int.fetchOne(database, sql: "PRAGMA secure_delete") } == 1)
    }

    @Test func testForeignKeysOn() async throws {
        let store = try HistoryStore.inMemory()
        #expect(try await store.writer.read { database in try Int.fetchOne(database, sql: "PRAGMA foreign_keys") } == 1)
        // An orphan representation is rejected.
        await #expect(throws: DatabaseError.self) {
            try await store.writer.write { database in
                try database.execute(sql: """
                INSERT INTO representation (itemId, pbIndex, type, ordinal, inlineData, byteSize)
                VALUES (999, 0, 'public.utf8-plain-text', 0, x'00', 1)
                """)
            }
        }
    }

    @Test func testJournalModeIsWAL() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        let mode = try await store.writer.read { database in try String.fetchOne(database, sql: "PRAGMA journal_mode") }
        #expect(mode == "wal")
        #expect(store.writer is DatabasePool)
        try await store.close()
    }

    /// The released migration is never edited (§4.6): v1 alone still makes exactly this.
    @Test func testMigratorAppliesV1Schema() async throws {
        let queue = try DatabaseQueue(configuration: DatabaseFactory.configuration())
        try DatabaseFactory.migrator().migrate(queue, upTo: Migrations.v1Initial)
        try await queue.read { database in
            #expect(try DatabaseFactory.migrator().appliedIdentifiers(database) == ["v1_initial"])
            #expect(try database.columns(in: "item").map(\.name) == [
                "id", "kind", "title", "searchText", "ocrText", "contentHash", "customTitle", "isPinned", "pinKey",
                "pinOrder", "copyCount", "firstCopiedAt", "lastCopiedAt", "sourceBundleID", "sourceName",
                "sourceIsRemote", "byteSize", "imageWidth", "imageHeight", "thumbnail", "colorHex", "fileCount",
            ])
            #expect(try database.columns(in: "representation").map(\.name) == [
                "id", "itemId", "pbIndex", "type", "ordinal", "inlineData", "blobName", "byteSize",
            ])
            let indexes = try Set(String.fetchAll(
                database,
                sql: "SELECT name FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%'"
            ))
            #expect(indexes == [
                "item_pinKey", "item_pin_lastCopied", "item_pin_firstCopied", "item_pin_copyCount", "item_pinOrder",
                "representation_itemId", "representation_blobName",
            ])
            let foreignKeys = try database.foreignKeys(on: "representation")
            #expect(foreignKeys.first?.destinationTable == "item")
        }
        // The CHECK constraints hold.
        await #expect(throws: DatabaseError.self) {
            try await queue.write { database in
                try database.execute(sql: """
                INSERT INTO item (kind, title, searchText, contentHash, firstCopiedAt, lastCopiedAt, byteSize)
                VALUES ('sound', 't', 't', x'01', 0, 0, 1)
                """)
            }
        }
    }

    /// Schema v2 (T-091, §4.2) on top of v1, also for a new database.
    @Test func testMigratorAppliesV2Schema() async throws {
        let store = try HistoryStore.inMemory()
        try await store.writer.read { database in
            #expect(try DatabaseFactory.migrator().appliedIdentifiers(database) == ["v1_initial", "v2_p2Extras"])
            let columns = try database.columns(in: "item").map(\.name)
            #expect(columns.count == 26)
            #expect(columns.suffix(4) == ["expiresAt", "isProtected", "collection", "hasMoreLines"])
            let added = try Set(String.fetchAll(
                database,
                sql: "SELECT name FROM sqlite_master WHERE type = 'index' AND name IN ('item_expiresAt', 'item_evictable')"
            ))
            #expect(added == ["item_expiresAt", "item_evictable"])
        }
    }

    @Test func testRefusesFutureMigration() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        try await store.writer.write { database in
            try database.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99_from_the_future')")
        }
        try await store.close()
        let before = try Data(contentsOf: temp.paths.databaseURL)

        await #expect(throws: HistoryStoreError.migrationFromFuture) {
            _ = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        }
        // Refusing doesn't touch the data: the file is unchanged and the marker is still there.
        #expect(try Data(contentsOf: temp.paths.databaseURL) == before)
        let queue = try DatabaseQueue(path: temp.paths.databaseURL.path)
        let identifiers = try await queue.read { database in try String.fetchAll(database, sql: "SELECT identifier FROM grdb_migrations") }
        #expect(identifiers.contains("v99_from_the_future"))
        try queue.close()
    }

    /// Architecture §6: a damaged database fails `integrity_check` at open, before any
    /// migration, and is left byte for byte as it was.
    @Test func testDamagedDatabaseFailsIntegrityCheckAtOpen() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        for index in 0 ..< 300 {
            _ = try await store.insertManualText("item \(index)", at: Date(timeIntervalSince1970: Double(index)))
        }
        try await store.close()
        try DatabaseDamage.overwriteMiddle(of: temp.paths.databaseURL)
        let before = try Self.contents(of: temp)

        await #expect(throws: HistoryStoreError.integrityFailed) {
            _ = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        }
        #expect(try Self.contents(of: temp) == before)

        // Without -wal and -shm (a copied file), the check leaves none behind either.
        for suffix in ["-wal", "-shm"] {
            try FileManager.default.removeItem(atPath: temp.paths.databaseURL.path + suffix)
        }
        let alone = try Self.contents(of: temp)
        await #expect(throws: HistoryStoreError.integrityFailed) {
            _ = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        }
        #expect(try Self.contents(of: temp) == alone)
        #expect(alone.keys.sorted() == ["history.sqlite"])
    }

    /// Every file below `temp` by name, with its bytes. The `-shm` file is left out of
    /// the bytes: it is SQLite's shared-memory WAL index, rewritten by every
    /// connection that reads the database, and holds no history content.
    private static func contents(of temp: TempDataDirectory) throws -> [String: Data] {
        try Dictionary(uniqueKeysWithValues: temp.allFiles().map { file in
            try (file.lastPathComponent, file.lastPathComponent.hasSuffix("-shm") ? Data() : Data(contentsOf: file))
        })
    }

    @Test func testReopensExistingDatabase() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let first = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        #expect(try await first.integrityCheck())
        try await first.close()
        let second = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        #expect(try await second.integrityCheck())
        try await second.close()
    }

    @Test func testDataDirectoryExcludedFromBackup() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("data", isDirectory: true))
        let store = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        let values = try paths.dataDirectory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
        try await store.close()
    }
}

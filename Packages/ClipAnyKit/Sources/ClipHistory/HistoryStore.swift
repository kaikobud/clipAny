import ClipShared
import Foundation
import GRDB
import os

/// The history store: GRDB over SQLite with `secure_delete` (ADR-0001, ADR-0010,
/// architecture §3.3).
///
/// A `Sendable` final class: GRDB's writer serializes writes and runs reads
/// concurrently, so the store holds no other mutable state. Nothing runs on the
/// main actor.
public final class HistoryStore: Sendable {
    let writer: any DatabaseWriter
    /// `nil` for the in-memory store.
    let paths: AppPaths?
    let clock: any Clock<Duration>
    /// Representation bytes above 256 KB (ADR-0010).
    let blobs: BlobStore
    /// Debounced WAL truncation after deletes; `nil` in memory (no WAL).
    let checkpoints: CheckpointScheduler?
    let logger = Log.logger(.store)
    /// Test seam: runs as the last step inside `record`'s transaction. A throw must
    /// roll back the whole record (NFR-18). Always `nil` in production.
    let recordFaultHook: (@Sendable (Database) throws -> Void)?

    init(
        writer: any DatabaseWriter,
        paths: AppPaths?,
        clock: any Clock<Duration>,
        blobs: BlobStore,
        recordFaultHook: (@Sendable (Database) throws -> Void)? = nil
    ) {
        self.writer = writer
        self.paths = paths
        self.clock = clock
        self.blobs = blobs
        self.recordFaultHook = recordFaultHook
        checkpoints = paths == nil ? nil : CheckpointScheduler(clock: clock) { [writer, logger] in
            do {
                try await Self.truncateWAL(writer)
            } catch {
                logger.error("WAL checkpoint failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Opens (creating if needed) `<data>/history.sqlite` in WAL mode and migrates it.
    ///
    /// - The data directory and `blobs/` are 0700, the data directory is excluded from
    ///   backups; the database, `-wal`, `-shm` and every blob are 0600 (NFR-13). Modes
    ///   are re-asserted at every open.
    /// - Throws ``HistoryStoreError/migrationFromFuture`` for a database written by a
    ///   newer clipAny, without changing it (§4.6).
    /// - Throws ``HistoryStoreError/integrityFailed`` when `PRAGMA integrity_check`
    ///   doesn't report "ok"; the app then offers Reset history or Quit (§6).
    ///
    /// Both checks run in ``preflight(_:)``, before the pool opens (GRDB's pool writes
    /// to the file when it opens), so a refused database is left byte for byte as it was.
    public static func openOnDisk(
        paths: AppPaths,
        clock: any Clock<Duration> = ContinuousClock()
    ) async throws -> HistoryStore {
        let fileManager = FileManager.default
        try paths.createDataDirectory(fileManager: fileManager)
        // SQLite gives -wal and -shm the database file's mode, so create it 0600 first.
        if fileManager.fileExists(atPath: paths.databaseURL.path) {
            try await preflight(paths.databaseURL.path)
        } else {
            fileManager.createFile(
                atPath: paths.databaseURL.path,
                contents: nil,
                attributes: [.posixPermissions: AppPaths.filePermissions]
            )
        }
        let pool: DatabasePool
        do {
            pool = try DatabasePool(path: paths.databaseURL.path, configuration: DatabaseFactory.configuration())
        } catch {
            throw HistoryStoreError.openFailed(String(describing: error))
        }
        try await migrate(pool)
        try assertFilePermissions(paths, fileManager: fileManager)
        let store = HistoryStore(writer: pool, paths: paths, clock: clock, blobs: BlobStore(directory: paths.blobsDirectory))
        try await store.sweepOrphanBlobs()
        try await store.blobs.assertPermissions()
        return store
    }

    /// A store in memory, with the same configuration and migrations (tests).
    ///
    /// Blobs (> 256 KB) go to `blobDirectory`, by default a new directory under the
    /// temporary directory.
    public static func inMemory(
        clock: any Clock<Duration> = ContinuousClock(),
        blobDirectory: URL? = nil
    ) throws -> HistoryStore {
        try inMemory(clock: clock, blobs: BlobStore(directory: blobDirectory ?? temporaryBlobDirectory()), recordFaultHook: nil)
    }

    static func inMemory(
        clock: any Clock<Duration>,
        blobs: BlobStore? = nil,
        recordFaultHook: (@Sendable (Database) throws -> Void)?
    ) throws -> HistoryStore {
        let queue = try DatabaseQueue(configuration: DatabaseFactory.configuration())
        try DatabaseFactory.migrator().migrate(queue)
        return HistoryStore(
            writer: queue,
            paths: nil,
            clock: clock,
            blobs: blobs ?? BlobStore(directory: temporaryBlobDirectory()),
            recordFaultHook: recordFaultHook
        )
    }

    private static func temporaryBlobDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("clipAny-memory-blobs-\(UUID().uuidString)", isDirectory: true)
    }

    /// Scrubs blob files no row references, and leftover temp files (ADR-0010, NFR-18).
    @discardableResult
    func sweepOrphanBlobs() async throws -> Int {
        let referenced = try await writer.read { database in
            try Set(String.fetchAll(database, sql: "SELECT blobName FROM representation WHERE blobName IS NOT NULL"))
        }
        let removed = try await blobs.sweepOrphans(referenced: referenced)
        if removed > 0 {
            logger.info("swept \(removed, privacy: .public) orphan blob files")
        }
        return removed
    }

    /// Checks an existing database through a plain connection that never writes to
    /// it (architecture §6, §4.6):
    /// - `PRAGMA integrity_check` must report "ok", else ``HistoryStoreError/integrityFailed``
    ///   (also when the file can't even be opened or read as a database);
    /// - a schema from a newer clipAny throws ``HistoryStoreError/migrationFromFuture``.
    ///
    /// SQLite may leave an empty `-wal` and its `-shm` behind after reading a WAL
    /// database; when this check created them, they are removed again.
    static func preflight(_ path: String) async throws {
        let fileManager = FileManager.default
        let sidecars = [path + "-wal", path + "-shm"]
        let existedBefore = sidecars.map { fileManager.fileExists(atPath: $0) }
        defer {
            let walIsEmpty = ((try? fileManager.attributesOfItem(atPath: sidecars[0]))?[.size] as? NSNumber)?.intValue == 0
            if walIsEmpty, !existedBefore[0] {
                for (sidecar, existed) in zip(sidecars, existedBefore) where !existed {
                    try? fileManager.removeItem(atPath: sidecar)
                }
            }
        }
        let queue: DatabaseQueue
        do {
            queue = try DatabaseQueue(path: path, configuration: DatabaseFactory.configuration())
        } catch {
            Log.logger(.store).error("the history could not be opened for checking: \(String(describing: error), privacy: .public)")
            throw HistoryStoreError.integrityFailed
        }
        let checked: (report: [String], superseded: Bool)?
        do {
            checked = try await queue.read { database in
                try (String.fetchAll(database, sql: "PRAGMA integrity_check"), DatabaseFactory.migrator().hasBeenSuperseded(database))
            }
        } catch {
            Log.logger(.store).error("integrity check could not run: \(String(describing: error), privacy: .public)")
            checked = nil
        }
        try? queue.close()
        guard let (report, superseded) = checked.map({ ($0.report, $0.superseded) }) else {
            throw HistoryStoreError.integrityFailed
        }
        guard report == ["ok"] else {
            Log.logger(.store).error("integrity check failed (\(report.count, privacy: .public) problems)")
            throw HistoryStoreError.integrityFailed
        }
        if superseded {
            throw HistoryStoreError.migrationFromFuture
        }
    }

    static func migrate(_ writer: any DatabaseWriter) async throws {
        let migrator = DatabaseFactory.migrator()
        let superseded = try await writer.read { database in try migrator.hasBeenSuperseded(database) }
        if superseded {
            throw HistoryStoreError.migrationFromFuture
        }
        do {
            try migrator.migrate(writer)
        } catch {
            throw HistoryStoreError.openFailed(String(describing: error))
        }
    }

    /// Sets 0600 on the database, `-wal` and `-shm` (those that exist).
    static func assertFilePermissions(_ paths: AppPaths, fileManager: FileManager) throws {
        for suffix in ["", "-wal", "-shm"] {
            let path = paths.databaseURL.path + suffix
            if fileManager.fileExists(atPath: path) {
                try fileManager.setAttributes([.posixPermissions: AppPaths.filePermissions], ofItemAtPath: path)
            }
        }
    }

    /// `PRAGMA wal_checkpoint(TRUNCATE)`: moves the WAL into the database and truncates
    /// `-wal` to 0 bytes, so no old frame keeps deleted content (ADR-0001).
    public func checkpointTruncate() async throws {
        try await Self.truncateWAL(writer)
    }

    static func truncateWAL(_ writer: any DatabaseWriter) async throws {
        _ = try await writer.writeWithoutTransaction { database in
            try database.checkpoint(.truncate)
        }
    }

    /// `PRAGMA integrity_check` (NFR-18).
    public func integrityCheck() async throws -> Bool {
        try await writer.read { database in
            try String.fetchAll(database, sql: "PRAGMA integrity_check") == ["ok"]
        }
    }

    /// Checkpoints immediately (on disk) and closes every connection, so no WAL frame
    /// with deleted content survives quitting. The store is unusable afterwards.
    public func close() async throws {
        await checkpoints?.cancel()
        if paths != nil {
            try await checkpointTruncate()
        }
        try writer.close()
    }
}

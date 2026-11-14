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
    let logger = Log.logger(.store)
    /// Test seam: runs as the last step inside `record`'s transaction. A throw must
    /// roll back the whole record (NFR-18). Always `nil` in production.
    let recordFaultHook: (@Sendable (Database) throws -> Void)?

    init(
        writer: any DatabaseWriter,
        paths: AppPaths?,
        clock: any Clock<Duration>,
        recordFaultHook: (@Sendable (Database) throws -> Void)? = nil
    ) {
        self.writer = writer
        self.paths = paths
        self.clock = clock
        self.recordFaultHook = recordFaultHook
    }

    /// Opens (creating if needed) `<data>/history.sqlite` in WAL mode and migrates it.
    ///
    /// - The data directory is 0700, excluded from backups; the database, `-wal` and
    ///   `-shm` are 0600 (NFR-13). Modes are re-asserted at every open.
    /// - Throws ``HistoryStoreError/migrationFromFuture`` for a database written by a
    ///   newer clipAny, without changing it (§4.6).
    public static func openOnDisk(
        paths: AppPaths,
        clock: any Clock<Duration> = ContinuousClock()
    ) async throws -> HistoryStore {
        let fileManager = FileManager.default
        try paths.createDataDirectory(fileManager: fileManager)
        // SQLite gives -wal and -shm the database file's mode, so create it 0600 first.
        if !fileManager.fileExists(atPath: paths.databaseURL.path) {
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
        return HistoryStore(writer: pool, paths: paths, clock: clock)
    }

    /// A store in memory, with the same configuration and migrations (tests).
    public static func inMemory(clock: any Clock<Duration> = ContinuousClock()) throws -> HistoryStore {
        try inMemory(clock: clock, recordFaultHook: nil)
    }

    static func inMemory(
        clock: any Clock<Duration>,
        recordFaultHook: (@Sendable (Database) throws -> Void)?
    ) throws -> HistoryStore {
        let queue = try DatabaseQueue(configuration: DatabaseFactory.configuration())
        try DatabaseFactory.migrator().migrate(queue)
        return HistoryStore(writer: queue, paths: nil, clock: clock, recordFaultHook: recordFaultHook)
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

    /// Checkpoints (on disk) and closes every connection. The store is unusable afterwards.
    public func close() async throws {
        if paths != nil {
            try await checkpointTruncate()
        }
        try writer.close()
    }
}

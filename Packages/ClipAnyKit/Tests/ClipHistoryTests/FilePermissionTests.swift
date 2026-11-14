import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipHistory

struct FilePermissionTests {
    private func mode(_ path: String) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    @Test func testDatabaseFilesAre0600AndDirectory0700() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("data", isDirectory: true))
        let store = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        // A write makes sure the WAL holds frames.
        try await store.writer.write { database in try database.execute(sql: "CREATE TABLE scratch (x)") }

        #expect(try mode(paths.dataDirectory.path) == 0o700)
        for suffix in ["", "-wal", "-shm"] {
            let path = paths.databaseURL.path + suffix
            #expect(FileManager.default.fileExists(atPath: path), "\(suffix) missing")
            #expect(try mode(path) == 0o600, "history.sqlite\(suffix)")
        }
        try await store.close()
    }

    @Test func testPermissionsReassertedAtOpen() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = temp.paths
        let first = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        try await first.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: paths.databaseURL.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.dataDirectory.path)

        let second = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        #expect(try mode(paths.databaseURL.path) == 0o600)
        #expect(try mode(paths.dataDirectory.path) == 0o700)
        try await second.close()
    }
}

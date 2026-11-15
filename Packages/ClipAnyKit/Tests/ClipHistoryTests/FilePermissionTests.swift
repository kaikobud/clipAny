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

    /// NFR-13 at every launch (each launch opens the store with `openOnDisk`): the
    /// directory, `blobs/`, the database files and every blob get their modes back.
    @Test func testPermissionsReassertedAtLaunch() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = temp.paths
        let first = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        _ = try await first.record(Fixtures.data(Data(repeating: 7, count: 300 * 1024)), policy: Fixtures.policy200)
        try await first.close()
        let blob = try #require(try FileManager.default.contentsOfDirectory(atPath: paths.blobsDirectory.path).first)
        let blobPath = paths.blobsDirectory.appendingPathComponent(blob).path
        let loosened: [(String, Int)] = [
            (paths.dataDirectory.path, 0o755), (paths.blobsDirectory.path, 0o755),
            (paths.databaseURL.path, 0o644), (blobPath, 0o644),
        ]
        for (path, mode) in loosened {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: path)
        }

        let second = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        #expect(try mode(paths.dataDirectory.path) == 0o700)
        #expect(try mode(paths.blobsDirectory.path) == 0o700)
        for suffix in ["", "-wal", "-shm"] where FileManager.default.fileExists(atPath: paths.databaseURL.path + suffix) {
            #expect(try mode(paths.databaseURL.path + suffix) == 0o600, "history.sqlite\(suffix)")
        }
        #expect(try mode(blobPath) == 0o600)
        try await second.close()
    }

    /// NFR-13: blob files are 0600 and `blobs/` is 0700 from the moment they exist.
    @Test func testBlobFilesAre0600() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = temp.paths
        let store = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        for index in 0 ..< 3 {
            _ = try await store.record(
                Fixtures.data(Data(repeating: UInt8(index + 1), count: 300 * 1024), at: Double(index)),
                policy: Fixtures.policy200
            )
        }
        let blobs = try FileManager.default.contentsOfDirectory(atPath: paths.blobsDirectory.path)
        #expect(blobs.count == 3)
        #expect(try mode(paths.blobsDirectory.path) == 0o700)
        for blob in blobs {
            #expect(try mode(paths.blobsDirectory.appendingPathComponent(blob).path) == 0o600, "\(blob)")
        }
        try await store.close()
    }
}

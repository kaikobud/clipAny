import ClipHistory
import ClipShared
import Foundation
import GRDB
import Testing
@testable import ClipAnyApp

/// A history that can't be opened at launch (architecture §6, NFR-18, NFR-10): the
/// app offers "Reset history" (the Erase all data scrub, then a new empty history)
/// or "Quit" (the files stay as they are). Runs against a damaged database in a
/// temporary directory; the alert is answered by the harness.
@MainActor
@Suite(.serialized)
struct StoreOpenFailureTests {
    private static let secret = "ZZ-DAMAGED-SECRET-41"

    /// Reset history scrubs the damaged database and the blobs (zero-filled, then
    /// unlinked), recreates an empty history and carries on starting up.
    @Test func testResetHistoryScrubsAndRecreates() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("data", isDirectory: true))
        let blobs = try await makeDamagedHistory(paths)
        let harness = EnvironmentHarness(dataPaths: paths)
        harness.storeFailureChoice = .resetHistory

        await harness.start()

        #expect(harness.storeFailures.map(\.reason) == [.damaged])
        #expect(harness.storeFailures.first?.canReset == true)
        let milestones = harness.environment.milestones
        #expect(milestones.contains(.storeFailed))
        #expect(milestones.firstIndex(of: .historyReset) ?? 99 < milestones.firstIndex(of: .storeOpened) ?? -1)
        #expect(harness.terminations == 0)
        let scrubbed = harness.zeroFills.entries
        #expect(Set(scrubbed.map(\.name)).isSuperset(of: ["history.sqlite"] + blobs))
        let allZero = scrubbed.allSatisfy(\.allZero)
        #expect(allZero)

        // A new, healthy, empty history that records again; the secret is gone.
        let store = try #require(harness.environment.store)
        #expect(try await store.integrityCheck())
        #expect(try await store.summaries(sort: .lastCopied).isEmpty)
        #expect(try temp.filesContaining(Data(Self.secret.utf8)).isEmpty)
        await harness.copy("after reset")
        #expect(harness.titles == ["after reset"])
        await harness.tearDown()
    }

    /// Quit terminates and leaves every file byte for byte as it was.
    @Test func testQuitLeavesFilesUntouched() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("data", isDirectory: true))
        _ = try await makeDamagedHistory(paths)
        let before = try contents(of: temp)
        let harness = EnvironmentHarness(dataPaths: paths)
        harness.storeFailureChoice = .quit

        await harness.start()

        #expect(harness.storeFailures.count == 1)
        #expect(harness.storeFailures.first?.canReset == true)
        #expect(harness.terminations == 1)
        #expect(harness.zeroFills.entries.isEmpty)
        #expect(harness.environment.store == nil)
        #expect(!harness.environment.milestones.contains(.storeOpened))
        #expect(try contents(of: temp) == before)
        await harness.tearDown()
    }

    /// §4.6: a history written by a newer clipAny is never reset, only Quit is offered
    /// (even if the answer were "reset"), and it stays unchanged.
    @Test func testNewerHistoryOffersQuitOnly() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = temp.paths
        let store = try await HistoryStore.openOnDisk(paths: paths)
        _ = try await store.insertManualText(Self.secret, at: Date())
        try await store.close()
        let queue = try DatabaseQueue(path: paths.databaseURL.path)
        try await queue.write { database in
            try database.execute(sql: "INSERT INTO grdb_migrations (identifier) VALUES ('v99_from_the_future')")
        }
        try queue.close()
        let before = try contents(of: temp)
        let harness = EnvironmentHarness(dataPaths: paths)
        harness.storeFailureChoice = .resetHistory

        await harness.start()

        #expect(harness.storeFailures.map(\.reason) == [.fromNewerVersion])
        #expect(harness.storeFailures.first?.canReset == false)
        #expect(harness.terminations == 1)
        #expect(harness.zeroFills.entries.isEmpty)
        #expect(try contents(of: temp) == before)
        await harness.tearDown()
    }

    // MARK: Helpers

    /// 300 items holding the secret plus one > 256 KB item (a blob file), closed, then
    /// the middle of the database file overwritten. Returns the blob file names.
    private func makeDamagedHistory(_ paths: AppPaths) async throws -> [String] {
        let store = try await HistoryStore.openOnDisk(paths: paths)
        let start = Date(timeIntervalSinceNow: -1000)
        for index in 0 ..< 300 {
            _ = try await store.insertManualText("\(Self.secret) \(index)", at: start.addingTimeInterval(Double(index)))
        }
        _ = try await store.insertManualText(String(repeating: "\(Self.secret) blob ", count: 20000), at: Date())
        try await store.close()
        try DatabaseDamage.overwriteMiddle(of: paths.databaseURL)
        let blobs = try FileManager.default.contentsOfDirectory(atPath: paths.blobsDirectory.path).filter { $0.hasSuffix(".bin") }
        #expect(blobs.count == 1)
        return blobs
    }

    /// Every file below `temp`, by relative path, with its bytes. The `-shm` file's
    /// bytes are left out: it is SQLite's shared-memory WAL index, rewritten by every
    /// connection that reads the database (here, the integrity check), and holds no
    /// history content. Its presence is still compared.
    private func contents(of temp: TempDataDirectory) throws -> [String: Data] {
        try Dictionary(uniqueKeysWithValues: temp.allFiles().map { file in
            let path = String(file.standardizedFileURL.path.dropFirst(temp.url.path.count))
            return try (path, path.hasSuffix("-shm") ? Data() : Data(contentsOf: file))
        })
    }
}

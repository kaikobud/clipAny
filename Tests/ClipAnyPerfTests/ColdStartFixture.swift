import ClipHistory
import ClipShared
import Foundation

/// The NFR-19 cold-start history (architecture §10): `PerfFixtures.coldStart()`, 9,999
/// text items and 100 images, recorded into an on-disk store in a `TempDataDirectory`
/// and closed the way the app leaves it on quit (WAL checkpointed and truncated).
/// Shared by `StartupPerformanceTests` and `LaunchPerformanceUITests`. Call
/// ``remove()`` when done.
struct ColdStartFixture {
    let directory: TempDataDirectory
    let itemCount: Int
    /// How long building it took.
    let buildSeconds: Double

    static func build() async throws -> ColdStartFixture {
        let begin = ContinuousClock.now
        let directory = try TempDataDirectory()
        do {
            let store = try await HistoryStore.openOnDisk(paths: directory.paths)
            let policy = RetentionPolicy(historyLimit: 1_000_000, sort: .lastCopied)
            let start = PerfFixtures.historyStart
            let specs = PerfFixtures.coldStart()
            for spec in specs {
                _ = try await store.record(spec.makeClip(capturedAt: start.addingTimeInterval(Double(spec.index))), policy: policy)
            }
            try await store.close()
            let elapsed = ContinuousClock.now - begin
            let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            return ColdStartFixture(directory: directory, itemCount: specs.count, buildSeconds: seconds)
        } catch {
            directory.remove()
            throw error
        }
    }

    /// A fresh copy of the fixture's data directory at `destination` (an APFS clone, so cheap).
    func copy(to destination: URL) throws {
        try FileManager.default.copyItem(at: directory.url, to: destination)
    }

    /// Bytes of `history.sqlite` (with any `-wal`) and of `blobs/`.
    func sizes() -> (database: Int64, blobs: Int64) {
        let files = directory.allFiles()
        func size(_ url: URL) -> Int64 {
            (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap(\.self).map(Int64.init) ?? 0
        }
        let blobs = files.filter { $0.path.contains("/blobs/") }.reduce(Int64(0)) { $0 + size($1) }
        let database = files.filter { $0.lastPathComponent.hasPrefix("history.sqlite") }.reduce(Int64(0)) { $0 + size($1) }
        return (database, blobs)
    }

    func remove() {
        directory.remove()
    }
}

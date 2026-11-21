import ClipHistory
import ClipSearch
import ClipShared
import ClipTestSupport
import Foundation

/// The standard fixture as the app indexes it, shared by the package's search
/// performance tests (NFR-02, NFR-07).
enum PerfSearchFixture {
    /// The standard fixture recorded into an on-disk store in a temporary directory
    /// (removed afterwards), and a real `SearchIndex` filled from
    /// `HistoryStore.searchDocuments()` (text capped at 100,000 characters). Also
    /// returns how long that full rebuild (`searchDocuments()` + `replaceAll`) took,
    /// in milliseconds.
    static func loadedIndex() async throws -> (SearchIndex, Double) {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let store = try await HistoryStore.openOnDisk(paths: directory.paths)
        let policy = RetentionPolicy(historyLimit: 1_000_000, sort: .lastCopied)
        let start = PerfFixtures.historyStart
        for spec in PerfFixtures.standard() {
            _ = try await store.record(spec.makeClip(capturedAt: start.addingTimeInterval(Double(spec.index))), policy: policy)
        }
        let index = SearchIndex()
        let begin = ContinuousClock.now
        try await index.replaceAll(store.searchDocuments())
        let rebuild = PerfStatistics.milliseconds(ContinuousClock.now - begin)
        try await store.close()
        return (index, rebuild)
    }
}

/// One line of measured values per test, as `make perf` collects them.
enum PerfReport {
    /// Writes `PERF <name> key=value …` to stderr and, with `PERF_REPORT_FILE`, appends
    /// it to that file.
    static func write(_ name: String, _ values: [(String, String)]) {
        let line = "PERF \(name) " + values.map { "\($0.0)=\($0.1)" }.joined(separator: " ") + "\n"
        FileHandle.standardError.write(Data(line.utf8))
        guard let path = ProcessInfo.processInfo.environment["PERF_REPORT_FILE"], !path.isEmpty else { return }
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    }

    /// Two decimals.
    static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

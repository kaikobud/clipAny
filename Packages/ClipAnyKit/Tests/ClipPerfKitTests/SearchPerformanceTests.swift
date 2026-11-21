import ClipHistory
import ClipSearch
import ClipShared
import ClipTestSupport
import Foundation
import XCTest

/// NFR-02: with the standard 1,000-item fixture, each keystroke of a 10-character
/// query typed one character at a time is searched in under 50 ms × the multiplier
/// at the 95th percentile, per mode, over 20 repetitions (200 keystrokes per mode).
///
/// The index is filled the way the app fills it: the fixture is recorded into an
/// on-disk store in a temporary directory, and `HistoryStore.searchDocuments()` (text
/// capped at 100,000 characters) goes into a real `SearchIndex`. Each keystroke is
/// one awaited `SearchIndex.search`, so Exact and Fuzzy narrow incrementally as in
/// the popup. Each repetition starts from the empty query.
///
/// Timing tests run only with `CLIPANY_PERF=1` (`make perf`, release build); the
/// coverage-instrumented `swift test` of `make ci` skips them.
final class SearchPerformanceTests: XCTestCase {
    static let budgetMilliseconds = 50.0
    static let repetitions = 20
    static let queryLength = 10

    func testExactP95Under50ms() async throws {
        try await assertP95(.exact)
    }

    func testFuzzyP95Under50ms() async throws {
        try await assertP95(.fuzzy)
    }

    func testRegexP95Under50ms() async throws {
        try await assertP95(.regex)
    }

    func testMixedP95Under50ms() async throws {
        try await assertP95(.mixed)
    }

    private func assertP95(_ mode: SearchMode, file: StaticString = #filePath, line: UInt = #line) async throws {
        try XCTSkipUnless(PerfEnvironment.isEnabled(), "timing tests run in `make perf` (\(PerfEnvironment.enabledKey)=1)")
        let multiplier = try XCTUnwrap(PerfEnvironment.multiplier(), "\(PerfEnvironment.multiplierKey) must be a positive number")
        let (index, rebuild) = try await Self.loadedIndex()
        let documents = await index.allDocuments
        XCTAssertEqual(documents.count, 1000, file: file, line: line)
        XCTAssertLessThanOrEqual(documents.map(\.text.count).max() ?? 0, NewClip.searchTextLimit, file: file, line: line)
        let query = try XCTUnwrap(Self.query(), file: file, line: line)

        var samples: [Double] = []
        var lastHits = 0
        for _ in 0 ..< Self.repetitions {
            _ = try await index.search("", mode: mode)
            for length in 1 ... query.count {
                let prefix = String(query.prefix(length))
                let start = ContinuousClock.now
                let hits = try await index.search(prefix, mode: mode)
                samples.append(PerfStatistics.milliseconds(ContinuousClock.now - start))
                lastHits = hits.count
            }
        }
        XCTAssertGreaterThan(lastHits, 0, "the full query matches its source item", file: file, line: line)
        let p95 = try XCTUnwrap(PerfStatistics.percentile(95, of: samples))
        let median = try XCTUnwrap(PerfStatistics.median(samples))
        let budget = Self.budgetMilliseconds * multiplier
        Self.report("search.\(mode.rawValue)", [
            ("keystrokes", "\(samples.count)"),
            ("median_ms", Self.format(median)),
            ("p95_ms", Self.format(p95)),
            ("max_ms", Self.format(samples.max() ?? 0)),
            ("hits_full_query", "\(lastHits)"),
            ("full_index_rebuild_ms", Self.format(rebuild)),
            ("budget_ms", Self.format(budget)),
            ("multiplier", Self.format(multiplier)),
        ])
        XCTAssertLessThan(p95, budget, "NFR-02 \(mode): p95 \(p95) ms over \(samples.count) keystrokes", file: file, line: line)
    }

    /// The standard fixture recorded into an on-disk store (removed afterwards) and
    /// indexed from its search documents. Also returns how long that full rebuild
    /// (`searchDocuments()` + `replaceAll`) took, in milliseconds.
    private static func loadedIndex() async throws -> (SearchIndex, Double) {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let store = try await HistoryStore.openOnDisk(paths: directory.paths)
        let policy = RetentionPolicy(historyLimit: 1_000_000, sort: .lastCopied)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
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

    /// A 10-character query from the fixture: the first word-aligned run of letters
    /// and spaces in the first medium-sized text item. Every prefix is a valid
    /// regular expression, and the whole query matches at least that item.
    static func query() -> String? {
        guard let spec = PerfFixtures.standard().first(where: {
            if case .text(.medium, _) = $0.content {
                return true
            }
            return false
        }), case let .text(_, length) = spec.content else { return nil }
        let characters = Array(PerfFixtures.text(length: length, seed: spec.seed))
        for start in 1 ..< max(characters.count - queryLength, 1) where characters[start - 1] == " " {
            let candidate = characters[start ..< start + queryLength]
            if candidate.allSatisfy({ $0.isLetter || $0 == " " }), candidate.first != " ", candidate.last != " " {
                return String(candidate)
            }
        }
        return nil
    }

    /// One line of measured values on stderr and, with `PERF_REPORT_FILE`, in that file.
    private static func report(_ name: String, _ values: [(String, String)]) {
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

    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

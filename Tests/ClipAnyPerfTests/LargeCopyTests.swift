import AppKit
import ClipSearch
import ClipShared
import XCTest
@testable import ClipAnyApp

/// NFR-06 / EC-01: a 10 MB text copy is recorded without stalling the main thread
/// for 250 ms × `PERF_BUDGET_MULTIPLIER`, stored in full, and searched over its
/// first 100,000 characters only.
///
/// The app is the full composition root over the standard 1,000-item fixture
/// (`PerfHarness`: on-disk temporary history, a uniquely named private pasteboard,
/// the real monitor and clock). The 10 MB text is generated (`PerfFixtures.largeText`)
/// and written by "another app" off the main thread; a main-actor heartbeat (10 ms)
/// records the longest gap until it is in the list.
@MainActor
final class LargeCopyTests: XCTestCase {
    private var harness: PerfHarness?

    override func setUp() async throws {
        let harness = try await PerfHarness()
        self.harness = harness
        try await harness.load(PerfFixtures.standard())
        await harness.start(expectingRows: 1000)
        harness.environment.settings.historySize = 9999
    }

    override func tearDown() async throws {
        await harness?.tearDown()
        harness = nil
    }

    func test10MBTextRecordedWithoutHang() async throws {
        let harness = try XCTUnwrap(harness)
        let text = PerfFixtures.largeText()
        let viewModel = harness.environment.viewModel

        let heartbeat = MainThreadHeartbeat()
        heartbeat.start()
        let start = ContinuousClock.now
        await harness.copyOffMain(text)
        let shown = await harness.waitUntil(timeout: 30) { viewModel.rows.count == 1001 }
        let latency = PerfStatistics.milliseconds(ContinuousClock.now - start)
        try await Task.sleep(for: .milliseconds(500)) // the work after the list update, too
        let maxGap = PerfStatistics.milliseconds(heartbeat.stop())
        XCTAssertTrue(shown, "the 10 MB copy reached the list")

        let row = try XCTUnwrap(viewModel.rows.first)
        XCTAssertEqual(row.summary.kind, .text)
        XCTAssertEqual(row.summary.title, "Large copy \(PerfFixtures.largeTextByteCount) bytes", "the title is the first line")
        XCTAssertEqual(row.summary.byteSize, Int64(PerfFixtures.largeTextByteCount))
        // Stored in full (a blob over 256 KB), not truncated.
        let content = try await harness.environment.history.content(for: row.id)
        XCTAssertEqual(content.plainText?.utf8.count, PerfFixtures.largeTextByteCount)
        XCTAssertTrue(harness.directory.allFiles().contains { $0.deletingLastPathComponent().lastPathComponent == "blobs" })

        let budget = PerfBudget.scaled(PerfBudget.hangMilliseconds)
        PerfReport.record("largeCopy10MB", [
            ("max_main_gap_ms", PerfReport.format(maxGap)),
            ("heartbeats", "\(heartbeat.beats)"),
            ("copy_to_row_ms", PerfReport.format(latency)),
            ("record_ms", PerfReport.format(harness.signposts.durations(.record).map(PerfStatistics.milliseconds).max() ?? 0)),
            ("budget_ms", PerfReport.format(budget)),
            ("multiplier", PerfReport.format(PerfBudget.multiplier())),
        ])
        XCTAssertLessThan(maxGap, budget, "NFR-06: longest main-thread gap \(maxGap) ms while a 10 MB copy was recorded")
    }

    /// NFR-06: the search index holds the first 100,000 characters of the 10 MB item:
    /// a word inside them finds it, a word only beyond them doesn't (in the index and
    /// in the popup).
    func testSearchIndexUsesFirst100kOf10MB() async throws {
        let harness = try XCTUnwrap(harness)
        let text = PerfFixtures.largeText()
        let viewModel = harness.environment.viewModel
        await harness.copyOffMain(text)
        let shown = await harness.waitUntil(timeout: 30) { viewModel.rows.count == 1001 }
        XCTAssertTrue(shown, "the 10 MB copy reached the list")
        let id = try XCTUnwrap(viewModel.rows.first?.id)

        let index = harness.environment.index
        // The list follows the store; the index is rebuilt right after (CaptureCoordinator).
        var document: SearchDocument?
        for _ in 0 ..< 200 where document == nil {
            document = await index.allDocuments.first { $0.id == id }
            if document == nil {
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        let indexed = try XCTUnwrap(document, "the 10 MB item was indexed")
        XCTAssertEqual(indexed.text.count, NewClip.searchTextLimit)
        XCTAssertEqual(indexed.text, String(text.prefix(NewClip.searchTextLimit)))

        let inside = try await index.search(PerfFixtures.largeTextInsideMarker, mode: .exact)
        XCTAssertEqual(inside.map(\.id), [id], "a word in the first 100,000 characters finds the item")
        for mode in SearchMode.allCases {
            let beyond = try await index.search(PerfFixtures.largeTextBeyondMarker, mode: mode)
            XCTAssertFalse(beyond.contains { $0.id == id }, "\(mode): a word beyond 100,000 characters doesn't")
        }

        viewModel.query = PerfFixtures.largeTextBeyondMarker
        let empty = await harness.waitUntil { viewModel.noResults }
        XCTAssertTrue(empty, "the popup finds nothing beyond 100,000 characters")
        viewModel.query = PerfFixtures.largeTextInsideMarker
        let found = await harness.waitUntil { viewModel.rows.map(\.id) == [id] }
        XCTAssertTrue(found, "the popup finds the item by a word inside the first 100,000 characters")
    }
}

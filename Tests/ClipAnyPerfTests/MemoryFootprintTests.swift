import AppKit
import ClipHistory
import ClipShared
import GRDB
import XCTest
@testable import ClipAnyApp

/// NFR-04 and EC-02: clipAny's `phys_footprint` (the figure `footprint` reports)
/// with 1,000 text items, after the popup opened and closed once.
///
/// Measured on the app as a process of its own (`StandaloneApp`: this Debug build,
/// DEBUG UI-test mode, the history in a temporary directory pre-seeded with the
/// fixture, a uniquely named private pasteboard), so neither XCTest, the Main Thread
/// Checker nor the test host's own composition root is counted. Debug is the larger
/// build (unoptimised, coverage counters), so the figure is conservative.
///
/// The preconditions are asserted, from the app's own log and from its store: the
/// history size it runs with, the items it keeps and lists, and for EC-02 that the
/// 8K image was recorded and its preview shown, the popup closed, and a later copy
/// recorded that replaced the image on the pasteboard.
@MainActor
final class MemoryFootprintTests: XCTestCase {
    static let itemCount = 1000
    static let largeImageSize = PixelSize(width: 7680, height: 4320)

    private var data: TempDataDirectory?
    private var app: StandaloneApp?

    override func setUp() async throws {
        let data = try TempDataDirectory()
        self.data = data
        let store = try await HistoryStore.openOnDisk(paths: data.paths)
        let policy = RetentionPolicy(historyLimit: 1_000_000, sort: .lastCopied)
        let start = PerfFixtures.historyStart
        for spec in PerfFixtures.textOnly(count: Self.itemCount) {
            _ = try await store.record(spec.makeClip(capturedAt: start.addingTimeInterval(Double(spec.index))), policy: policy)
        }
        try await store.close()
    }

    override func tearDown() async throws {
        if let app {
            await app.terminate()
            NSPasteboard(name: NSPasteboard.Name(app.pasteboardName)).releaseGlobally()
        }
        app = nil
        data?.remove()
        data = nil
    }

    /// NFR-04: 1,000 text items, the popup opened and closed once; 2 s later the
    /// footprint is under 80 MB × the multiplier.
    func testRSSUnder80MBWith1000TextItems() async throws {
        let app = try launch()
        let footprint = try await openCloseAndSettle(app)
        let kept = try items()
        let budget = PerfBudget.scaled(PerfBudget.footprintMegabytes)
        PerfReport.record("footprint.1000text", [
            ("phys_footprint_mb", PerfReport.format(footprint)),
            ("budget_mb", PerfReport.format(budget)),
            ("multiplier", PerfReport.format(PerfBudget.multiplier())),
            ("items_stored", "\(kept.count)"),
            ("rows_listed", "\(app.loggedValue("rows") ?? -1)"),
            ("history_size", "\(app.loggedValue("historySize") ?? -1)"),
        ])
        XCTAssertEqual(kept.count, Self.itemCount, "all 1,000 items are still in the store")
        XCTAssertEqual(kept.filter { $0.kind != "text" }.count, 0, "text items only")
        XCTAssertLessThan(footprint, budget, "NFR-04: phys_footprint \(footprint) MB with 1,000 text items")
    }

    /// EC-02 (human decisions of 2026-11-22 and 2026-11-23): an 8K screenshot (7680 ×
    /// 4320, drawn in code) is copied and recorded, the popup opens with it selected and
    /// its preview is shown, the popup closes, and a later copy replaces the image on the
    /// pasteboard. 2 s later the footprint is within the NFR-04 budget + 30 MB, and the
    /// original stays on disk as a blob. About 30 MB of the excess is freed memory the
    /// allocator keeps dirty (T-077 in docs/03-tasks.md). The figure while the image is
    /// still the pasteboard content (`after_close_mb`) is reported only.
    func testLargeImageFootprintReturnsAfterClose() async throws {
        let app = try launch()
        let data = try XCTUnwrap(data)
        let before = try await openCloseAndSettle(app)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(app.pasteboardName))

        let recordedFootprint = try await copyLargeImage(to: pasteboard, app)
        let open = try await openWithPreview(app)
        let after = try await closeAndSettle(app)
        let later = try await copyText(to: pasteboard, app)

        let budget = PerfBudget.scaled(PerfBudget.largeImageFootprintMegabytes)
        PerfReport.record("footprint.8kImage", [
            ("before_mb", PerfReport.format(before)),
            ("recorded_mb", PerfReport.format(recordedFootprint)),
            ("preview_open_mb", PerfReport.format(open)),
            ("after_close_mb", PerfReport.format(after)),
            ("after_later_copy_mb", PerfReport.format(later)),
            ("budget_mb", PerfReport.format(budget)),
            ("multiplier", PerfReport.format(PerfBudget.multiplier())),
        ])
        XCTAssertLessThanOrEqual(
            later, budget,
            "EC-02: phys_footprint \(later) MB 2 s after a later copy replaced the 8K image (\(after) MB after the popup closed)"
        )

        // The figure is for the whole history: nothing was evicted by the new copies,
        // and the image's original is still a blob on disk.
        await app.terminate()
        let store = try await HistoryStore.openOnDisk(paths: data.paths)
        let summaries = try await store.summaries(sort: .lastCopied)
        try await store.close()
        XCTAssertEqual(summaries.count, Self.itemCount + 2)
        XCTAssertEqual(summaries.prefix(2).map(\.kind), [.text, .image])
        XCTAssertTrue(hasBlob(data), "the original stays on disk as a blob")
    }

    // MARK: Steps

    private func launch() throws -> StandaloneApp {
        let data = try XCTUnwrap(data)
        let app = try StandaloneApp(dataDirectory: data.url, opensPopup: true)
        self.app = app
        return app
    }

    /// Waits for the popup the app opens once its history is loaded, lets it draw,
    /// closes it, waits 2 s and returns the footprint in MB. The app must run with the
    /// history size that keeps every item, and the popup must have listed them all.
    private func openCloseAndSettle(_ app: StandaloneApp) async throws -> Double {
        let opened = await app.waitUntil(timeout: 60) { app.panelWindowCount() >= 1 && app.markCount("popup.items") == 1 }
        XCTAssertTrue(opened, "the popup opened and listed the history")
        XCTAssertEqual(app.loggedValue("historySize"), StandaloneApp.historySize, "the history size the app runs with")
        XCTAssertEqual(app.loggedValue("rows"), Self.itemCount, "the popup listed every item")
        XCTAssertEqual(try items().count, Self.itemCount, "every item is in the store")
        try await Task.sleep(for: .seconds(1))
        return try await closeAndSettle(app)
    }

    /// Closes the popup, waits 2 s and returns the footprint in MB.
    private func closeAndSettle(_ app: StandaloneApp) async throws -> Double {
        let closedBefore = app.markCount("popupClosed")
        app.request(UITestRequests.closePopup)
        let closed = await app.waitUntil(timeout: 10) {
            app.panelWindowCount() == 0 && app.markCount("popupClosed") == closedBefore + 1
        }
        XCTAssertTrue(closed, "the popup (and preview) closed")
        try await Task.sleep(for: .seconds(2))
        return try XCTUnwrap(app.footprintMegabytes())
    }

    /// Copies the 8K image and waits until the app has recorded it.
    private func copyLargeImage(to pasteboard: NSPasteboard, _ app: StandaloneApp) async throws -> Double {
        let data = try XCTUnwrap(data)
        let png = try XCTUnwrap(PerfFixtures.png(size: Self.largeImageSize, seed: 8))
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setData(png, forType: .png))
        let expected = StoredItem(kind: "image", title: nil, pixelSize: Self.largeImageSize)
        let recorded = try await waitForNewest(expected, count: Self.itemCount + 1, app)
        XCTAssertTrue(recorded, "the 8K image was recorded")
        XCTAssertTrue(hasBlob(data), "the 8K original was stored as a blob")
        try await Task.sleep(for: .seconds(1))
        return try XCTUnwrap(app.footprintMegabytes())
    }

    /// Opens the popup with the newest item selected and its preview, and returns the
    /// footprint 3 s later.
    private func openWithPreview(_ app: StandaloneApp) async throws -> Double {
        app.request(UITestRequests.openPopup)
        let opened = await app.waitUntil(timeout: 10) { app.panelWindowCount() >= 1 && app.markCount("popup.items") == 2 }
        XCTAssertTrue(opened, "the popup opened")
        XCTAssertEqual(app.loggedValue("rows"), Self.itemCount + 1)
        try await Task.sleep(for: .milliseconds(500))
        app.request(UITestRequests.togglePreview)
        let previewed = await app.waitUntil(timeout: 10) { app.panelWindowCount() >= 2 && app.markCount("preview.image") == 1 }
        XCTAssertTrue(previewed, "the preview opened beside the popup and shows an image")
        XCTAssertEqual(app.loggedValue("previewPixelWidth"), Self.largeImageSize.width, "of the 8K original")
        XCTAssertEqual(app.loggedValue("previewPixelHeight"), Self.largeImageSize.height)
        try await Task.sleep(for: .seconds(3)) // the 8K image is downsampled for the preview
        return try XCTUnwrap(app.footprintMegabytes())
    }

    /// A later copy replaces the image on the pasteboard; once the app has recorded it,
    /// waits 2 s and returns the footprint in MB.
    private func copyText(to pasteboard: NSPasteboard, _ app: StandaloneApp) async throws -> Double {
        let text = "EC-02 later copy \(UUID().uuidString)"
        pasteboard.clearContents()
        XCTAssertTrue(pasteboard.setString(text, forType: .string))
        let recorded = try await waitForNewest(StoredItem(kind: "text", title: text, pixelSize: nil), count: Self.itemCount + 2, app)
        XCTAssertTrue(recorded, "the later copy was recorded")
        XCTAssertNil(pasteboard.data(forType: .png), "the pasteboard no longer holds the image")
        XCTAssertNil(pasteboard.data(forType: .tiff))
        XCTAssertEqual(pasteboard.pasteboardItems?.flatMap(\.types), [.string], "nothing but the later copy")
        try await Task.sleep(for: .seconds(2))
        return try XCTUnwrap(app.footprintMegabytes())
    }

    // MARK: The store (read through a read-only connection of its own)

    /// Waits until the app's store holds `count` items and `newest` is the newest one.
    private func waitForNewest(_ newest: StoredItem, count: Int, _ app: StandaloneApp) async throws -> Bool {
        await app.waitUntil(timeout: 30) { (try? items()).map { $0.count == count && $0.first == newest } ?? false }
    }

    /// The stored items, most recently copied first.
    private func items() throws -> [StoredItem] {
        let data = try XCTUnwrap(data)
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: data.paths.databaseURL.path, configuration: configuration)
        defer { try? queue.close() }
        return try queue.read { database in
            try Row.fetchAll(database, sql: "SELECT kind, title, imageWidth, imageHeight FROM item ORDER BY lastCopiedAt DESC").map { row in
                let kind: String = row["kind"]
                let title: String = row["title"]
                let width: Int? = row["imageWidth"]
                let height: Int? = row["imageHeight"]
                let pixelSize = width.flatMap { width in height.map { PixelSize(width: width, height: $0) } }
                return StoredItem(kind: kind, title: kind == "image" ? nil : title, pixelSize: pixelSize)
            }
        }
    }

    private func hasBlob(_ data: TempDataDirectory) -> Bool {
        data.allFiles().contains {
            $0.deletingLastPathComponent().lastPathComponent == "blobs" && !$0.lastPathComponent.hasPrefix(".tmp")
        }
    }
}

/// What a stored item is: its kind, its title (text only) and its pixel size (images).
private struct StoredItem: Equatable {
    let kind: String
    let title: String?
    let pixelSize: PixelSize?
}

import AppKit
import ClipHistory
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// Expiry through the real composition root (F-63), on an injected clock and date.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ExpiryTests {
    private static let day: TimeInterval = 86400

    /// The date moves with the clock, from the real time of the start: copies made through
    /// the monitor carry real dates.
    private func harness(_ directory: TempDataDirectory, clock: ManualClock) -> EnvironmentHarness {
        let start = Date()
        return EnvironmentHarness(dataPaths: directory.paths) { dependencies in
            dependencies.expiryClock = clock
            dependencies.now = { start.addingTimeInterval(clock.now.offset / .seconds(1)) }
        }
    }

    /// F-63 AC1 on launch: what is too old is gone before the list and the search index are
    /// read; off (the default) removes nothing.
    @Test func testOldItemsRemovedAtLaunchBeforeTheListIsRead() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let store = try await HistoryStore.openOnDisk(paths: directory.paths)
        for (text, days) in [("eight days", 8.0), ("six days", 6.0)] {
            _ = try await store.insertManualText(text, at: Date().addingTimeInterval(-days * Self.day))
        }
        try await store.close()

        let off = harness(directory, clock: ManualClock())
        await off.start()
        #expect(off.titles == ["six days", "eight days"])
        await off.tearDown()

        let harness = harness(directory, clock: ManualClock())
        harness.environment.settings.expiryEnabled = true
        harness.environment.settings.expiryDays = 7
        await harness.start()
        #expect(harness.titles == ["six days"])
        #expect(try await harness.environment.index.search("days", mode: .exact).count == 1)
        await harness.tearDown()
    }

    /// F-63 AC2 from the preview: "1 hour", then 61 minutes; the row, the search document
    /// and the bytes are gone.
    @Test func testPreviewExpiryRemovesItemRowAndSearchDocument() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let clock = ManualClock()
        let harness = harness(directory, clock: clock)
        await harness.start()
        harness.environment.settings.previewAutoOpen = false
        await harness.copy("stays")
        await harness.copy("ZZ-SECRET-123")
        await harness.openPopup()
        let viewModel = harness.environment.viewModel
        try viewModel.select(#require(viewModel.rows.first { $0.title == "ZZ-SECRET-123" }?.id))
        await viewModel.handle(.togglePreview)
        let expires = Date().addingTimeInterval(3600)
        await viewModel.preview.expire(after: .hour)
        await harness.waitUntil { viewModel.preview.metadata?.expires != nil }
        let stored = try #require(viewModel.preview.metadata?.expires)
        #expect(abs(stored.timeIntervalSince(expires)) < 60)

        // The sweeper waits for that time now, not for the next hourly sweep.
        for _ in 0 ..< 300 where clock.sleeperCount == 0 {
            try? await Task.sleep(for: .milliseconds(10))
        }
        clock.advance(by: .seconds(61 * 60))
        await harness.waitUntil { harness.titles == ["stays"] }
        #expect(harness.titles == ["stays"])
        for _ in 0 ..< 300 where try await !harness.environment.index.search("ZZ", mode: .exact).isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(try await harness.environment.index.search("ZZ", mode: .exact).isEmpty)
        await harness.tearDown()
        #expect(try directory.filesContaining(Data("ZZ-SECRET-123".utf8)).isEmpty)
    }

    /// Quitting stops the sweeper: nothing sleeps on its clock any more.
    @Test func testShutdownStopsTheSweeper() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let clock = ManualClock()
        let harness = harness(directory, clock: clock)
        await harness.start()
        await clock.waitForSleepers()
        #expect(clock.sleeperCount == 1)
        await harness.tearDown()
        await harness.waitUntil { clock.sleeperCount == 0 }
        #expect(clock.sleeperCount == 0)
    }
}

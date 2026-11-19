import AppKit
import ClipHistory
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// Quitting (F-44, ADR-0001): the quit hook runs with an injected terminator, so no
/// real app quits; the history is an on-disk store in a temporary directory, opened
/// again afterwards as a relaunch would.
@MainActor
@Suite(.serialized)
struct LifecycleCoordinatorTests {
    /// 3 pins and 10 unpinned items, recorded through the monitor.
    private func fill(_ harness: EnvironmentHarness) async throws {
        for index in 1 ... 13 {
            await harness.copy("item \(index)")
        }
        let summaries = try await harness.environment.history.summaries(sort: .lastCopied)
        for summary in summaries.prefix(3) {
            _ = try await harness.environment.history.pin(summary.id)
        }
        await harness.waitUntil { harness.environment.viewModel.rows.filter(\.isPinned).count == 3 }
    }

    /// Asks to quit, as `applicationShouldTerminate` does, and waits for the reply.
    private func quit(_ harness: EnvironmentHarness) async {
        let reply = harness.environment.lifecycle.shouldTerminate()
        #expect(reply == .terminateLater, "the app waits for the history")
        await harness.waitUntil { !harness.terminationReplies.isEmpty }
        #expect(harness.terminationReplies == [true])
    }

    /// F-44 AC1: with "Clear history on quit" on, 3 pins and 10 items → after quitting
    /// and relaunching only the 3 pins remain. The clear (the Clear command's
    /// scrubbing path) finished before the app was allowed to exit.
    @Test func testClearOnQuitKeepsPins() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let harness = EnvironmentHarness(dataPaths: directory.paths)
        await harness.start()
        try await fill(harness)
        harness.environment.settings.clearOnQuit = true

        await quit(harness)

        #expect(harness.milestonesAtReply.contains(.clearedOnQuit), "cleared before the reply")
        // A second quit request while quitting doesn't start the work again.
        #expect(harness.environment.lifecycle.shouldTerminate() == .terminateLater)
        #expect(harness.terminationReplies == [true])
        await harness.tearDown()
        let reopened = try await HistoryStore.openOnDisk(paths: directory.paths)
        let summaries = try await reopened.summaries(sort: .lastCopied)
        #expect(summaries.count == 3)
        let allPinned = summaries.allSatisfy(\.isPinned)
        #expect(allPinned)
        #expect(try directory.filesContaining(Data("item 4".utf8)).isEmpty, "the cleared items were scrubbed")
        try await reopened.close()
    }

    /// F-44 AC2: with it off (the default), all 13 items remain after a relaunch.
    @Test func testClearOnQuitOffKeepsAll() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let harness = EnvironmentHarness(dataPaths: directory.paths)
        await harness.start()
        try await fill(harness)
        #expect(!harness.environment.settings.clearOnQuit)

        await quit(harness)

        #expect(!harness.milestonesAtReply.contains(.clearedOnQuit))
        await harness.tearDown()
        let reopened = try await HistoryStore.openOnDisk(paths: directory.paths)
        #expect(try await reopened.summaries(sort: .lastCopied).count == 13)
        try await reopened.close()
    }
}

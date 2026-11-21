import AppKit
import ClipHistory
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// EC-13 / NFR-18: after sleep and wake, the popup's list is reloaded from the store
/// and no item is lost.
@MainActor
@Suite(.serialized)
struct WakeReloadTests {
    /// The composed app on an on-disk history. While "asleep", a second connection
    /// changes an item's title behind the live list's back (a change its observation
    /// can't see: the list is now out of sync). A simulated `didWake` notification
    /// reloads the list from the store: the change shows, and the count is unchanged.
    @Test func testWakeReloadsAndCountUnchanged() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let harness = EnvironmentHarness(dataPaths: directory.paths)
        await harness.start()
        for number in 1 ... 30 {
            await harness.copy("wake item \(number)")
        }
        let store = try #require(harness.environment.store)
        let countBefore = try await store.summaries(sort: .lastCopied).count
        #expect(countBefore == 30)
        #expect(harness.titles.count == 30)

        harness.workspaceNotifications.post(name: NSWorkspace.willSleepNotification, object: nil)
        let other = try await HistoryStore.openOnDisk(paths: directory.paths)
        let target = try #require(harness.environment.viewModel.rows.last?.id)
        try await other.setCustomTitle("renamed while asleep", for: target)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!harness.titles.contains("renamed while asleep"), "the live list missed the change: out of sync")

        harness.workspaceNotifications.post(name: NSWorkspace.didWakeNotification, object: nil)
        await harness.waitUntil { harness.titles.contains("renamed while asleep") }
        #expect(harness.titles.contains("renamed while asleep"), "reloaded from the store on wake")
        #expect(harness.titles.count == countBefore)
        #expect(try await store.summaries(sort: .lastCopied).count == countBefore, "no item lost")
        #expect(try await store.integrityCheck())

        // Polling resumed: the next copy is recorded.
        await harness.copy("after wake")
        #expect(harness.titles.count == countBefore + 1)
        try await other.close()
        await harness.tearDown()
    }
}

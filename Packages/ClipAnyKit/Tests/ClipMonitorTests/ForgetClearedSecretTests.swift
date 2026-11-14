import ClipHistory
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipMonitor

/// F-42 / EC-08 / I-10: a password manager clears the pasteboard while its copy is
/// still current, and that item leaves history.
@Suite(.timeLimit(.minutes(1)))
struct ForgetClearedSecretTests {
    private static let interval: Duration = .milliseconds(500)

    /// Copies `text` and waits for the event of the tick that handles it.
    private func copy(_ text: String, extraTypes: [String] = [], in harness: MonitorHarness) async -> MonitorEvent? {
        harness.fake.copyText(text, extraTypes: extraTypes)
        await harness.advance(Self.interval)
        return await harness.nextEvent()
    }

    private func recordedID(_ event: MonitorEvent?) -> ItemID? {
        if case let .recorded(id, _) = event {
            return id
        }
        return nil
    }

    /// Proves no event is pending: the next event must belong to a fresh copy.
    private func expectNoPendingEvent(_ harness: MonitorHarness) async {
        let probe = await copy("probe-\(UUID().uuidString)", in: harness)
        #expect(recordedID(probe) != nil, "an unexpected event was pending: \(String(describing: probe))")
    }

    @Test func testClearedPasteboardRemovesLastRecordedItemWithin1s() async throws {
        let harness = try MonitorHarness()
        await harness.monitor.start()
        _ = await copy("neighbour", in: harness)
        let secret = try #require(await recordedID(copy("p@ss", in: harness)))
        #expect(try await harness.titles() == ["p@ss", "neighbour"])

        // The password manager empties the pasteboard while "p@ss" is current.
        harness.fake.externalClear()
        let clearedAt = harness.clock.now
        await harness.advance(Self.interval)

        #expect(await harness.nextEvent() == .forgotten(secret))
        #expect(clearedAt.duration(to: harness.clock.now) <= .seconds(1))
        #expect(try await harness.titles() == ["neighbour"])
        await harness.monitor.stop()
    }

    @Test func testClearAfterAnotherCopyDoesNotRemoveOlderItem() async throws {
        let harness = try MonitorHarness(rules: CaptureRules(ignoredTypes: ["com.example.secret"]))
        await harness.monitor.start()
        _ = await copy("p@ss", in: harness)
        let other = try #require(await recordedID(copy("other", in: harness)))

        // "other" is current, so only it can be forgotten (I-10).
        harness.fake.externalClear()
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent() == .forgotten(other))
        #expect(try await harness.titles() == ["p@ss"])

        // A copy that wasn't recorded also stands between the item and the clear.
        _ = await copy("again", in: harness)
        #expect(await copy("skipped", extraTypes: ["com.example.secret"], in: harness) == .skipped(.ignoredType("com.example.secret")))
        harness.fake.externalClear()
        await harness.advance(Self.interval)
        await expectNoPendingEvent(harness)
        #expect(try await harness.titles().contains("again"))
        #expect(try await harness.titles().contains("p@ss"))
        await harness.monitor.stop()
    }

    @Test func testOwnClearDoesNotForget() async throws {
        let harness = try MonitorHarness()
        await harness.monitor.start()
        _ = await copy("p@ss", in: harness)

        // clipAny clears the pasteboard itself (F-45): a self-write.
        _ = await harness.service.clearContents()
        await harness.advance(Self.interval)
        await expectNoPendingEvent(harness)

        // A later external clear concerns the probe, not "p@ss".
        #expect(try await harness.titles().contains("p@ss"))
        harness.fake.externalClear()
        await harness.advance(Self.interval)
        guard case .forgotten = await harness.nextEvent() else {
            Issue.record("the current probe item was not forgotten")
            return
        }
        #expect(try await harness.titles() == ["p@ss"])
        // A clear with nothing current forgets nothing.
        harness.fake.externalClear()
        await harness.advance(Self.interval)
        await expectNoPendingEvent(harness)
        await harness.monitor.stop()
    }

    @Test func testForgottenItemIsScrubbed() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths)
        let harness = try MonitorHarness(store: store)
        await harness.monitor.start()
        _ = await copy("neighbour before", in: harness)
        let secret = "SECRET-\(UUID().uuidString)"
        let id = try #require(await recordedID(copy(secret, in: harness)))
        #expect(try !temp.filesContaining(Data(secret.utf8)).isEmpty)

        harness.fake.externalClear()
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent() == .forgotten(id))
        await harness.monitor.stop()
        try await store.close()

        // F-65 / NFR-13: the scrubbing delete leaves no copy in any file.
        #expect(try temp.filesContaining(Data(secret.utf8)).isEmpty)
        #expect(try !temp.filesContaining(Data("neighbour before".utf8)).isEmpty)
    }
}

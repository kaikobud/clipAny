import ClipHistory
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipMonitor

@Suite(.timeLimit(.minutes(1)))
struct ClipboardMonitorTests {
    private static let interval: Duration = .milliseconds(500)

    @Test func testRecordsNewCopyAfterOneInterval() async throws {
        let harness = try MonitorHarness()
        #expect(await !harness.monitor.isRunning)
        await harness.monitor.start()
        #expect(await harness.monitor.isRunning)

        harness.fake.copyText("alpha")
        await harness.advance(Self.interval - .milliseconds(1))
        #expect(harness.fake.dataReadCount == 0)

        await harness.advance(.milliseconds(1))
        let event = await harness.nextEvent()
        let id = try #require(try await harness.store.summaries(sort: .lastCopied).first?.id)
        #expect(event == .recorded(id, kind: .text))
        // F-01 AC1: within 1 s (one 500 ms interval) "alpha" is item 1.
        #expect(try await harness.titles() == ["alpha"])
        #expect(harness.clock.now.offset <= .seconds(1))
        await harness.monitor.stop()
        #expect(await !harness.monitor.isRunning)
    }

    @Test func testTwoCopies300msApartAt200msInterval() async throws {
        let harness = try MonitorHarness(rules: CaptureRules(checkInterval: .milliseconds(200)))
        await harness.monitor.start()

        harness.fake.copyText("first") // t = 0
        await harness.advance(.milliseconds(200)) // tick at 200
        await harness.advance(.milliseconds(100)) // t = 300
        harness.fake.copyText("second")
        await harness.advance(.milliseconds(100)) // tick at 400

        #expect(try await harness.titles() == ["second", "first"])
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        await harness.monitor.stop()
    }

    @Test func testNoReadWhenChangeCountUnchanged() async throws {
        let harness = try MonitorHarness()
        await harness.monitor.start()
        harness.fake.copyText("once")
        await harness.advance(Self.interval)
        _ = await harness.nextEvent()
        let typeReads = harness.fake.typeReadCount
        let dataReads = harness.fake.dataReadCount
        let countReads = harness.fake.changeCountReadCount

        for _ in 0 ..< 10 {
            await harness.advance(Self.interval)
        }

        // NFR-03: an idle tick is one changeCount read, nothing else.
        #expect(harness.fake.typeReadCount == typeReads)
        #expect(harness.fake.dataReadCount == dataReads)
        #expect(harness.fake.changeCountReadCount == countReads + 10)
        #expect(try await harness.titles() == ["once"])
        await harness.monitor.stop()
    }

    /// Architecture §6: each external copy is one `record` interval, from the
    /// snapshot to the store's answer; an idle tick (no change) emits none.
    @Test func testRecordSignpostWrapsEachCopy() async throws {
        let recorder = SignpostRecorder()
        let harness = try MonitorHarness(signposts: recorder.signposter())
        await harness.monitor.start()
        await harness.advance(Self.interval)
        #expect(recorder.events.isEmpty, "an idle tick emits no signpost")

        harness.fake.copyText("signposted")
        await harness.advance(Self.interval)
        _ = await harness.nextEvent()
        #expect(recorder.events(.record).map(\.phase) == [.begin, .end])
        #expect(recorder.durations(.record).count == 1)
        #expect(try await harness.titles() == ["signposted"])

        await harness.advance(Self.interval)
        #expect(recorder.events.count == 2)
        await harness.monitor.stop()
    }

    @Test func testSelfWriteTouchesInsteadOfRecording() async throws {
        let harness = try MonitorHarness()
        await harness.monitor.start()
        harness.fake.copyText("alpha")
        await harness.advance(Self.interval)
        guard case let .recorded(id, _) = await harness.nextEvent() else {
            Issue.record("alpha was not recorded")
            return
        }
        harness.fake.copyText("beta")
        await harness.advance(Self.interval)
        _ = await harness.nextEvent()

        // clipAny copies "alpha" back (F-21): a self-write.
        let content = try await harness.store.content(for: id)
        _ = await harness.service.write(content, mode: .full)
        await harness.advance(Self.interval)

        #expect(await harness.nextEvent() == .touched(id))
        let summaries = try await harness.store.summaries(sort: .lastCopied)
        #expect(summaries.map(\.title) == ["alpha", "beta"])
        // EC-25 / I-02: the timestamp moved, the copy count did not.
        #expect(summaries[0].copyCount == 1)
        #expect(summaries[0].lastCopiedAt == harness.currentDate)
        #expect(summaries[0].firstCopiedAt < summaries[0].lastCopiedAt)
        await harness.monitor.stop()
    }

    @Test func testPauseOnSleepResumeChecksImmediately() async throws {
        let harness = try MonitorHarness()
        await harness.monitor.start()
        await harness.settle()

        await harness.monitor.pause()
        #expect(harness.clock.sleeperCount == 0)
        let countReads = harness.fake.changeCountReadCount
        harness.fake.copyText("copied while asleep")
        harness.clock.advance(by: .seconds(30))
        #expect(harness.fake.changeCountReadCount == countReads)
        #expect(try await harness.titles().isEmpty)

        // EC-13: on wake the change is picked up at once, without waiting an interval.
        let wokeAt = harness.clock.now
        await harness.monitor.resume()
        #expect(harness.clock.now == wokeAt)
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        #expect(try await harness.titles() == ["copied while asleep"])
        // Polling continues afterwards.
        await harness.settle()
        #expect(harness.clock.sleeperCount == 1)
        await harness.monitor.resume() // not asleep: no-op
        await harness.monitor.stop()
    }

    @Test func testIntervalChangeRestartsLoop() async throws {
        let harness = try MonitorHarness()
        await harness.monitor.start()
        await harness.settle()

        await harness.monitor.update(rules: CaptureRules(checkInterval: .milliseconds(200)))
        await harness.settle()
        // The old loop is gone: one sleeper, on the new interval.
        #expect(harness.clock.sleeperCount == 1)

        harness.fake.copyText("fast")
        await harness.advance(.milliseconds(200))
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)

        // Same interval: no restart, the pending sleep keeps its deadline.
        await harness.monitor.update(rules: CaptureRules(
            checkInterval: .milliseconds(200),
            retention: RetentionPolicy(historyLimit: 5, sort: .lastCopied)
        ))
        harness.fake.copyText("next")
        await harness.advance(.milliseconds(200))
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        #expect(harness.clock.sleeperCount == 1)
        await harness.monitor.stop()
        #expect(harness.clock.sleeperCount == 0)
    }

    @MainActor
    @Test func testPollingNeverRunsOnMainThread() async throws {
        let harness = try MonitorHarness()
        // Driven from the main actor; the reads must still happen elsewhere (NFR-05).
        await harness.monitor.start()
        harness.fake.copyText("from main")
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        harness.fake.copyText("direct tick")
        await harness.monitor.tick()
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        _ = await harness.service.clearContents()

        #expect(harness.fake.changeCountReadCount > 0)
        #expect(harness.fake.dataReadCount > 0)
        #expect(harness.fake.mainThreadAccessCount == 0)
        await harness.monitor.stop()
    }

    @Test func testRuntimeSwitchesAndSkipEvents() async throws {
        let harness = try MonitorHarness(rules: CaptureRules(maxItemBytes: 1000))
        await harness.monitor.start()

        await harness.monitor.setPaused(true)
        #expect(await harness.monitor.isPaused)
        harness.fake.copyText("paused copy")
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .skipped(.paused))
        await harness.monitor.setPaused(false)

        await harness.monitor.ignoreNextCopy()
        harness.fake.copyText("ignored once")
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .skipped(.ignoreNext))

        harness.fake.copyText("   \n")
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .skipped(.emptyText))

        harness.fake.copy([[TypedData(type: "com.example.custom", data: Data("x".utf8))]])
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .skipped(.unsupported))

        harness.fake.copy([[TypedData(type: PasteboardType.plainText, data: Data(count: 2000))]])
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .tooLarge(bytes: 2000))

        harness.fake.copyText("moving")
        harness.fake.scheduleChangesDuringRead(2)
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .skipped(.unstable))

        harness.fake.copyText("recorded")
        await harness.monitor.tick()
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        #expect(try await harness.titles() == ["recorded"])
        await harness.monitor.stop()
    }

    /// F-41 AC2: "ignore next copy" skips exactly the next external copy; the one
    /// after it is recorded. clipAny's own writes and a cleared pasteboard don't use it up.
    @Test func testIgnoreNextSkipsExactlyOne() async throws {
        let harness = try MonitorHarness()
        await harness.monitor.start()
        func copy(_ text: String) async -> MonitorEvent? {
            harness.fake.copyText(text)
            await harness.monitor.tick()
            return await harness.nextEvent()
        }

        await harness.monitor.ignoreNextCopy()
        #expect(await harness.monitor.isIgnoringNextCopy)
        // Neither clipAny's own write nor an emptied pasteboard is "the next copy".
        _ = await harness.service.write(ClipContent(id: ItemID(99), kind: .text, representations: [
            Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data("own".utf8)),
        ]), mode: .full)
        await harness.monitor.tick()
        harness.fake.externalClear()
        await harness.monitor.tick()
        #expect(await harness.monitor.isIgnoringNextCopy)

        #expect(await copy("secret one") == .skipped(.ignoreNext))
        #expect(await !harness.monitor.isIgnoringNextCopy)
        #expect(await copy("second").map(Self.isRecorded) == true)
        #expect(await copy("third").map(Self.isRecorded) == true)
        #expect(try await harness.titles() == ["third", "second"])

        // Armed twice before a copy: still one copy.
        await harness.monitor.ignoreNextCopy()
        await harness.monitor.ignoreNextCopy()
        #expect(await copy("skipped") == .skipped(.ignoreNext))
        #expect(await copy("kept").map(Self.isRecorded) == true)
        await harness.monitor.stop()
    }

    /// F-40: the monitor applies the ignore patterns of its current rules, compiled
    /// once per update; invalid ones are skipped (AC2).
    @Test func testIgnorePatternsFollowRuleUpdates() async throws {
        let harness = try MonitorHarness(rules: CaptureRules(ignoredRegexes: ["(", "^sk-"]))
        func copy(_ text: String) async -> MonitorEvent? {
            harness.fake.copyText(text)
            await harness.monitor.tick()
            return await harness.nextEvent()
        }

        #expect(await copy("sk-secret") == .skipped(.ignoredRegex))
        #expect(await copy("not a key").map(Self.isRecorded) == true)

        await harness.monitor.update(rules: CaptureRules(ignoredRegexes: ["^not"]))
        #expect(await copy("sk-secret").map(Self.isRecorded) == true)
        #expect(await copy("not again") == .skipped(.ignoredRegex))

        await harness.monitor.update(rules: CaptureRules())
        #expect(await copy("not again").map(Self.isRecorded) == true)
        #expect(try await harness.titles() == ["not again", "sk-secret", "not a key"])
    }

    @Test func testMergeAndEvictionEvents() async throws {
        let harness = try MonitorHarness(rules: CaptureRules(retention: RetentionPolicy(historyLimit: 2, sort: .lastCopied)))
        // Not started: each direct tick handles the change; the clock only moves the time stamps.
        func copy(_ text: String) async -> MonitorEvent? {
            harness.clock.advance(by: .seconds(1))
            harness.fake.copyText(text)
            await harness.monitor.tick()
            return await harness.nextEvent()
        }
        _ = await copy("one")
        _ = await copy("two")
        let ids = try await harness.store.summaries(sort: .lastCopied).map(\.id) // [two, one]

        #expect(await copy("one") == .merged(ids[1]))
        #expect(await copy("three").map(Self.isRecorded) == true)
        // "two" is now the least recently copied item.
        #expect(await harness.nextEvent() == .evicted([ids[0]]))
        #expect(try await harness.titles() == ["three", "one"])
    }

    private static func isRecorded(_ event: MonitorEvent) -> Bool {
        if case .recorded = event {
            return true
        }
        return false
    }
}

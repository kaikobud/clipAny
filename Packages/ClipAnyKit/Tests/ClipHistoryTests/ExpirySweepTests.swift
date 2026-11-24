import ClipShared
import ClipTestSupport
import Foundation
import os
import Testing
@testable import ClipHistory

/// Per-item expiry and "delete unpinned items older than N days" (F-63, I-11), on an
/// injected clock and date.
@Suite(.timeLimit(.minutes(1)))
struct ExpirySweepTests {
    private static let day: TimeInterval = 86400

    /// A store with its sweeper; the date moves with the clock.
    private final class Harness: Sendable {
        let store: HistoryStore
        let clock: ManualClock
        let sweeper: ExpirySweeper
        private let age: OSAllocatedUnfairLock<TimeInterval?>
        private let removed: OSAllocatedUnfairLock<[ItemID]>

        init(_ store: HistoryStore, clock: ManualClock = ManualClock(), days: Int? = nil) {
            let age = OSAllocatedUnfairLock(initialState: days.map { Double($0) * ExpirySweepTests.day })
            let removed = OSAllocatedUnfairLock<[ItemID]>(initialState: [])
            self.store = store
            self.clock = clock
            self.age = age
            self.removed = removed
            sweeper = ExpirySweeper(
                store: store,
                clock: clock,
                now: { Fixtures.epoch.addingTimeInterval(clock.now.offset / .seconds(1)) },
                maximumAge: { age.withLock { $0 } },
                didRemove: { ids in removed.withLock { $0 += ids } }
            )
        }

        var removedIDs: [ItemID] {
            removed.withLock { $0 }
        }

        func setDays(_ days: Int?) {
            age.withLock { $0 = days.map { Double($0) * ExpirySweepTests.day } }
        }

        /// Moves the clock and lets the sweep that is due finish (it sleeps again after).
        func advance(_ duration: Duration) async {
            await clock.waitForSleepers()
            clock.advance(by: duration)
            await clock.waitForSleepers()
        }
    }

    /// An item last copied `days` days before the start.
    private func record(_ store: HistoryStore, _ text: String, daysAgo days: Double) async throws -> ItemID {
        try await store.record(Fixtures.text(text, at: -days * Self.day), policy: Fixtures.policy200).id
    }

    /// F-63 AC1: 7 days; an item last copied 8 days ago goes, one of 6 days stays.
    @Test func testUnpinnedOlderThan7DaysRemovedOnSweep() async throws {
        let store = try HistoryStore.inMemory()
        let old = try await record(store, "eight days", daysAgo: 8)
        _ = try await record(store, "six days", daysAgo: 6)
        let harness = Harness(store, days: 7)
        await harness.sweeper.start()
        #expect(try await Fixtures.titles(store) == ["six days"])
        #expect(harness.removedIDs == [old])
        await harness.sweeper.stop()
    }

    /// F-63 AC1: on launch and then every hour, not in between; off removes nothing, and
    /// a changed setting waits for the next hourly sweep.
    @Test func testSweepRunsOnLaunchAndHourly() async throws {
        let store = try HistoryStore.inMemory()
        _ = try await record(store, "at launch", daysAgo: 7.1)
        _ = try await record(store, "in 90 minutes", daysAgo: 7 - 1.5 / 24)
        _ = try await record(store, "two days", daysAgo: 2)
        let harness = Harness(store, days: 7)
        await harness.sweeper.start()
        #expect(try await Fixtures.titles(store) == ["two days", "in 90 minutes"], "swept on launch")

        await harness.advance(.seconds(3600))
        #expect(try await Fixtures.titles(store).count == 2, "not old enough after one hour")
        await harness.advance(.seconds(3599))
        #expect(try await Fixtures.titles(store).count == 2, "old enough, but no sweep is due")
        await harness.advance(.seconds(1))
        #expect(try await Fixtures.titles(store) == ["two days"], "the second hourly sweep")

        harness.setDays(1)
        let ttl = try await store.record(Fixtures.text("30 minutes", at: 7200), policy: Fixtures.policy200).id
        try await store.setExpiry(Fixtures.time(7200 + 1800), for: ttl)
        await harness.sweeper.reschedule()
        await harness.advance(.seconds(1800))
        #expect(try await Fixtures.titles(store) == ["two days"], "a changed age limit waits for the hourly sweep")
        harness.setDays(nil)
        await harness.advance(.seconds(1800))
        #expect(try await Fixtures.titles(store) == ["two days"], "off")
        await harness.sweeper.stop()
    }

    /// F-63 AC2: a 1-hour time to live, set while the app runs, ends on time although the
    /// hourly sweeps fall at other times; gone after 61 minutes. Other items stay.
    @Test func testPerItemTTLRemovedAfter61Minutes() async throws {
        let store = try HistoryStore.inMemory()
        let other = try await store.record(Fixtures.text("other", at: 0), policy: Fixtures.policy200).id
        let id = try await store.record(Fixtures.text("one hour", at: 1), policy: Fixtures.policy200).id
        let harness = Harness(store)
        await harness.sweeper.start()
        await harness.advance(.seconds(1800))

        // 30 minutes after launch: the hour ends at 1 h 30, between two hourly sweeps.
        try await store.setExpiry(Fixtures.time(1800 + 3600), for: id)
        await harness.sweeper.reschedule()
        await harness.advance(.seconds(1800))
        await harness.advance(.seconds(1799))
        #expect(try await Fixtures.itemCount(store) == 2, "59 minutes 59 seconds")
        await harness.advance(.seconds(61))
        #expect(try await store.summaries(sort: .lastCopied).map(\.id) == [other])
        #expect(harness.removedIDs == [id])
        #expect(try await store.nextExpiry() == nil)

        // Set back to never in time.
        try await store.setExpiry(Fixtures.time(9000), for: other)
        try await store.setExpiry(nil, for: other)
        await harness.sweeper.reschedule()
        await harness.advance(.seconds(3600))
        await harness.advance(.seconds(3600))
        #expect(try await Fixtures.itemCount(store) == 1)
        await #expect(throws: HistoryStoreError.notFound(id)) { try await store.setExpiry(nil, for: id) }
        await harness.sweeper.stop()
    }

    /// F-63 AC2, F-65: neither rule leaves the content in a file.
    @Test func testExpiredItemScrubbed() async throws {
        let needle = Data("ZZ-SECRET-123".utf8)
        for perItem in [true, false] {
            let temp = try TempDataDirectory()
            defer { temp.remove() }
            let clock = ManualClock()
            let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: clock)
            _ = try await record(store, "keeps", daysAgo: 0)
            let text = try await record(store, "password: ZZ-SECRET-123", daysAgo: 8)
            let long = String(repeating: "ZZ-SECRET-123 ", count: 30000)
            let blob = try await record(store, long, daysAgo: 9)
            #expect(try temp.filesContaining(needle).count >= 2, "the database and a blob")
            if perItem {
                for id in [text, blob] {
                    try await store.setExpiry(Fixtures.time(-1), for: id)
                }
            }
            let harness = Harness(store, clock: clock, days: perItem ? nil : 7)
            await harness.sweeper.start()
            await harness.sweeper.stop()
            #expect(Set(harness.removedIDs) == [text, blob])
            try await store.close()
            #expect(try temp.filesContaining(needle).isEmpty)
        }
    }

    /// The age limit spares pins, protected items and snippets; an item's own time to
    /// live ends for a pin too.
    @Test func testPinsNeverExpireByGlobalRule() async throws {
        let store = try HistoryStore.inMemory()
        let pin = try await record(store, "pin", daysAgo: 100)
        let protected = try await record(store, "protected", daysAgo: 100)
        let snippet = try await record(store, "snippet", daysAgo: 100)
        let plain = try await record(store, "plain", daysAgo: 100)
        try await Fixtures.pin(store, [pin])
        try await Fixtures.protect(store, [protected])
        try await Fixtures.makeSnippets(store, [snippet])
        let harness = Harness(store, days: 1)
        await harness.sweeper.start()
        #expect(harness.removedIDs == [plain])

        try await store.setExpiry(Fixtures.time(600), for: pin)
        await harness.sweeper.reschedule()
        await harness.advance(.seconds(600))
        #expect(harness.removedIDs == [plain, pin])
        await harness.sweeper.stop()
    }

    /// After a failed sweep it waits a minute instead of trying again and again.
    @Test func testFailedSweepWaitsBeforeTheNext() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let store = try await HistoryStore.openOnDisk(paths: temp.paths, clock: ManualClock())
        let id = try await record(store, "expired", daysAgo: 0)
        try await store.setExpiry(Fixtures.time(-1), for: id)
        try await store.writer.write { database in
            try database.execute(sql: "CREATE TRIGGER refuse BEFORE DELETE ON item BEGIN SELECT RAISE(ABORT, 'refused'); END")
        }
        let harness = Harness(store)
        await harness.sweeper.start()
        #expect(harness.removedIDs.isEmpty)
        try await store.writer.write { database in try database.execute(sql: "DROP TRIGGER refuse") }
        await harness.advance(.seconds(59))
        #expect(harness.removedIDs.isEmpty)
        await harness.advance(.seconds(1))
        #expect(harness.removedIDs == [id])
        await harness.sweeper.stop()
        try await store.close()
    }
}

import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipHistory
@testable import ClipMonitor

/// The maximum item size in the monitor (F-66, EC-01): skip, truncate, and reading that stops.
@Suite(.timeLimit(.minutes(1)))
struct MaxItemSizeTests {
    private static func rules(_ limit: Int64, _ behaviour: OversizeBehaviour) -> CaptureRules {
        CaptureRules(maxItemBytes: limit, oversizeBehaviour: behaviour)
    }

    /// I-14: "Truncate" keeps a text copy's plain text cut to the limit, never in the
    /// middle of a character, and drops its rich text; the event says it was cut.
    @Test func testTruncateModeTruncatesText() async throws {
        let harness = try MonitorHarness(rules: Self.rules(1001, .truncate))
        let text = String(repeating: "ä", count: 1500) // 2 bytes each: 3,000 bytes
        harness.fake.copy([[
            TypedData(type: PasteboardType.plainText, data: Data(text.utf8)),
            TypedData(type: PasteboardType.rtf, data: Data(count: 3000)),
        ]])
        await harness.monitor.tick()
        guard case let .recorded(id, kind: .text) = await harness.nextEvent() else {
            Issue.record("the cut text is recorded")
            return
        }
        #expect(await harness.nextEvent() == .truncated(bytes: 3000))
        let content = try await harness.store.content(for: id)
        #expect(content.representations.map(\.type) == [PasteboardType.plainText])
        #expect(content.plainText == String(repeating: "ä", count: 500), "1,000 bytes: the half character is left out")

        // Within the limit nothing is cut and the rich text stays.
        harness.fake.copy([[
            TypedData(type: PasteboardType.plainText, data: Data("short".utf8)),
            TypedData(type: PasteboardType.rtf, data: Data(count: 100)),
        ]])
        await harness.monitor.tick()
        guard case let .recorded(short, kind: .richText) = await harness.nextEvent() else {
            Issue.record("a small copy is recorded whole")
            return
        }
        #expect(try await harness.store.content(for: short).representations.count == 2)
    }

    /// I-14: images and files are never cut; over the limit they are skipped in "Truncate" too.
    @Test func testImagesOverLimitSkippedEvenInTruncate() async throws {
        let harness = try MonitorHarness(rules: Self.rules(1000, .truncate))
        harness.fake.copy([[TypedData(type: PasteboardType.png, data: Data(count: 2000))]])
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .tooLarge(bytes: 2000))

        harness.fake.copy([[
            TypedData(type: PasteboardType.fileURL, data: Data("file:///tmp/a".utf8)),
            TypedData(type: PasteboardType.plainText, data: Data(count: 2000)),
        ]])
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .tooLarge(bytes: 2013))
        #expect(try await harness.store.summaries(sort: .lastCopied).isEmpty)
    }

    /// F-66, EC-01: in "Skip" reading stops at the first representation past the limit,
    /// so a huge copy is never read whole; nothing is stored.
    @Test func testReadingStopsOnceLimitExceeded() async throws {
        let harness = try MonitorHarness(rules: Self.rules(1000, .skip))
        harness.fake.copy([
            [TypedData(type: PasteboardType.png, data: Data(count: 600))],
            [TypedData(type: PasteboardType.png, data: Data(count: 600))],
            [TypedData(type: PasteboardType.png, data: Data(count: 600))],
        ])
        let readsBefore = harness.fake.dataReadCount
        await harness.monitor.tick()
        #expect(await harness.nextEvent() == .tooLarge(bytes: 1200))
        #expect(harness.fake.dataReadCount - readsBefore == 2, "the third image is never read")
        #expect(try await harness.store.summaries(sort: .lastCopied).isEmpty)

        // The same change isn't read again at the next poll: one event per copy.
        await harness.monitor.tick()
        #expect(harness.fake.dataReadCount - readsBefore == 2)
    }
}

import ClipPopupUI
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// The maximum item size through the real composition root (F-66): the notice.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct MaxItemSizeTests {
    /// Another app copies `text`; waits until the monitor's event for it is handled.
    private func copy(_ harness: EnvironmentHarness, _ text: String) async {
        let handled = harness.environment.capture.handledEventCount
        _ = harness.pasteboard.copyText(text)
        await harness.environment.monitor?.tick()
        await harness.waitUntil { harness.environment.capture.handledEventCount > handled }
    }

    /// F-66 AC1: with the defaults (50 MB, Skip), 60 MB of text creates no item, and the
    /// popup says the copy was too large.
    @Test func testSixtyMBTextSkippedWithNotice() async {
        let harness = EnvironmentHarness()
        #expect(harness.environment.settings.maxItemSizeMB == 50)
        #expect(harness.environment.settings.oversizeBehaviour == .skip)
        await harness.start()
        await harness.copy("small")
        await copy(harness, String(repeating: "x", count: 60 * 1_048_576))
        #expect(harness.titles == ["small"])
        await harness.openPopup()
        #expect(harness.environment.viewModel.notice == .copyTooLarge(limitMB: 50))
        let message = PopupNotice.copyTooLarge(limitMB: 50).message
        #expect(message == "The last copy was larger than 50 MB, so it was not saved. ⌘V still pastes it.")
    }

    /// F-66 AC1: one notice per copy; later polls of the same copy add none.
    @Test func testNoticeShownOncePerCopy() async {
        let harness = EnvironmentHarness()
        harness.environment.settings.maxItemSizeMB = 1
        await harness.start()
        await harness.openPopup()
        var shown: [PopupNotice] = []
        let forward = harness.environment.capture.copyNotice
        harness.environment.capture.copyNotice = { notice in
            shown.append(notice)
            forward?(notice)
        }
        let big = String(repeating: "y", count: 2 * 1_048_576)
        await copy(harness, big)
        #expect(shown == [.copyTooLarge(limitMB: 1)])
        #expect(harness.environment.viewModel.notice == .copyTooLarge(limitMB: 1))
        let handled = harness.environment.capture.handledEventCount
        for _ in 0 ..< 3 {
            await harness.environment.monitor?.tick()
        }
        #expect(harness.environment.capture.handledEventCount == handled, "the same copy isn't read again")
        #expect(shown.count == 1)
        await copy(harness, big + "z")
        #expect(shown == [.copyTooLarge(limitMB: 1), .copyTooLarge(limitMB: 1)])
        #expect(harness.titles.isEmpty)
    }

    /// I-14: with "Truncate", a larger text copy is saved cut to the limit, and the
    /// popup says so.
    @Test func testTruncatedTextSavedWithNotice() async throws {
        let harness = EnvironmentHarness()
        harness.environment.settings.maxItemSizeMB = 1
        harness.environment.settings.oversizeBehaviour = .truncate
        await harness.start()
        await copy(harness, String(repeating: "t", count: 3 * 1_048_576))
        await harness.waitUntil { harness.titles.count == 1 }
        let summary = try #require(try await harness.environment.history.summaries(sort: .lastCopied).first)
        #expect(try await harness.environment.history.content(for: summary.id).plainText?.utf8.count == 1_048_576)
        await harness.openPopup()
        #expect(harness.environment.viewModel.notice == .copyTruncated(limitMB: 1))
    }
}

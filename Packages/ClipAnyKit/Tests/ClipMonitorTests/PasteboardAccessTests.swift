import AppKit
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipMonitor

/// macOS clipboard privacy (T-111, `NSPasteboard.accessBehavior`, macOS 15.4+): the
/// monitor asks for the access state only when a copy is there to read, and reads no
/// content while macOS would ask or deny.
@Suite(.timeLimit(.minutes(1)))
struct PasteboardAccessTests {
    private static let interval: Duration = .milliseconds(500)

    /// Always Deny: the copy is neither read nor recorded; the monitor reports the block,
    /// which the app shows as a dimmed icon and a popup notice.
    @Test func testDenyPausesRecordingWithNotice() async throws {
        let harness = try MonitorHarness()
        harness.fake.access = .deny
        await harness.monitor.start()

        harness.fake.copyText("secret")
        await harness.advance(Self.interval)

        #expect(await harness.nextEvent() == .accessBlocked(.deny))
        #expect(harness.fake.dataReadCount == 0)
        #expect(harness.fake.typeReadCount == 0)
        #expect(try await harness.titles().isEmpty)
        await harness.monitor.stop()
    }

    /// Ask: the state is read once per new copy, never on a poll without a change, and
    /// no content is read, so macOS never shows its alert on a poll.
    @Test func testAskStateNeverReadsOnEveryPoll() async throws {
        let harness = try MonitorHarness()
        harness.fake.access = .ask
        await harness.monitor.start()
        #expect(harness.fake.accessReadCount == 0, "starting reads no state")

        harness.fake.copyText("one")
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent() == .accessBlocked(.ask))
        #expect(harness.fake.accessReadCount == 1)

        for _ in 0 ..< 10 {
            await harness.advance(Self.interval)
        }
        #expect(harness.fake.accessReadCount == 1, "no state read without a change")

        harness.fake.copyText("two")
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent() == .accessBlocked(.ask))
        #expect(harness.fake.accessReadCount == 2)
        #expect(harness.fake.dataReadCount == 0)
        #expect(harness.fake.typeReadCount == 0)
        #expect(try await harness.titles().isEmpty)
        await harness.monitor.stop()
    }

    /// Always Allow: recorded as before; the state was read once for the copy.
    @Test func testAllowRecordsAsBefore() async throws {
        let harness = try MonitorHarness()
        harness.fake.access = .unrestricted
        await harness.monitor.start()

        harness.fake.copyText("alpha")
        await harness.advance(Self.interval)

        let id = try #require(try await harness.store.summaries(sort: .lastCopied).first?.id)
        #expect(await harness.nextEvent() == .recorded(id, kind: .text))
        #expect(try await harness.titles() == ["alpha"])
        #expect(harness.fake.accessReadCount == 1)
        await harness.monitor.stop()
    }

    /// Before macOS 15.4 there is no access state: unrestricted, as before. A named
    /// pasteboard (tests, UI tests) never asks the general pasteboard: unrestricted,
    /// unless a UI test fixes the state. macOS's values map to the four states; an
    /// unknown future value blocks rather than risk an alert on every copy.
    @Test func testBefore15_4Unchanged() {
        #expect(SystemPasteboard.access(fromBehavior: nil) == .unrestricted, "before macOS 15.4")
        #expect(SystemPasteboard.access(fromBehavior: 0) == .notYetAsked)
        #expect(SystemPasteboard.access(fromBehavior: 1) == .ask)
        #expect(SystemPasteboard.access(fromBehavior: 2) == .unrestricted)
        #expect(SystemPasteboard.access(fromBehavior: 3) == .deny)
        #expect(SystemPasteboard.access(fromBehavior: 99) == .ask)

        let named = NSPasteboard(name: NSPasteboard.Name("clipany-access-\(UUID().uuidString)"))
        defer { named.releaseGlobally() }
        #expect(SystemPasteboard(named).access == .unrestricted)
        #expect(SystemPasteboard(named, fixedAccess: .deny).access == .deny)
    }

    /// Recording resumes by itself at the next copy once access is allowed: from Ask,
    /// and from Default once the explainer was acknowledged (the first read is allowed).
    @Test func testRecordingResumesWhenAllowed() async throws {
        let harness = try MonitorHarness()
        harness.fake.access = .ask
        await harness.monitor.start()
        harness.fake.copyText("blocked")
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent() == .accessBlocked(.ask))

        harness.fake.access = .unrestricted
        harness.fake.copyText("allowed")
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent() == .accessRestored)
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        #expect(try await harness.titles() == ["allowed"])

        harness.fake.access = .notYetAsked
        harness.fake.copyText("waiting")
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent() == .accessBlocked(.notYetAsked), "no read before the explainer")

        await harness.monitor.setFirstReadAllowed(true)
        harness.fake.copyText("first read")
        await harness.advance(Self.interval)
        #expect(await harness.nextEvent() == .accessRestored)
        #expect(await harness.nextEvent().map(Self.isRecorded) == true)
        #expect(try await harness.titles() == ["first read", "allowed"])
        await harness.monitor.stop()
    }

    private static func isRecorded(_ event: MonitorEvent) -> Bool {
        if case .recorded = event {
            return true
        }
        return false
    }
}

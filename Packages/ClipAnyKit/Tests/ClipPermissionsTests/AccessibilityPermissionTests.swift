import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPermissions

/// Records which AX function the permission calls.
@MainActor
private final class AXRecorder {
    var trusted = false
    var trustChecks = 0
    var prompts: [[String: Any]] = []

    func permission(clock: any Clock<Duration> = ManualClock()) -> AccessibilityPermission {
        AccessibilityPermission(
            prompter: AccessibilityPrompter { [self] options in
                prompts.append(options as? [String: Any] ?? [:])
                return trusted
            },
            isTrustedFunction: { [self] in
                trustChecks += 1
                return trusted
            },
            clock: clock
        )
    }
}

@MainActor
struct AccessibilityPermissionTests {
    /// `isTrusted` uses the non-prompting check only (NFR-12).
    @Test func testIsTrustedNeverPrompts() {
        let recorder = AXRecorder()
        let permission = recorder.permission()

        #expect(permission.isTrusted == false)
        recorder.trusted = true
        #expect(permission.isTrusted == true)
        for _ in 0 ..< 10 {
            _ = permission.isTrusted
        }

        #expect(recorder.trustChecks == 12)
        #expect(recorder.prompts.isEmpty)
    }

    @Test func testRequestSystemPromptGoesThroughThePrompter() {
        let recorder = AXRecorder()
        let permission = recorder.permission()

        permission.requestSystemPrompt(reason: .userEnabledAutoPaste)

        #expect(recorder.prompts.count == 1)
        #expect(recorder.prompts.first?["AXTrustedCheckOptionPrompt"] as? Bool == true)
    }

    /// The stream yields the current state, then each flip, polled on the injected clock.
    @Test func testTrustChangesStreamEmitsOnFlip() async {
        let recorder = AXRecorder()
        let clock = ManualClock()
        let permission = recorder.permission(clock: clock)
        var iterator = permission.trustChanges(pollEvery: .seconds(1), timeout: .seconds(120)).makeAsyncIterator()

        #expect(await iterator.next() == false)

        // No change: polls, but yields nothing new.
        await clock.waitForSleepers()
        clock.advance(by: .seconds(1))
        await clock.waitForSleepers()
        #expect(recorder.trustChecks == 2)

        recorder.trusted = true
        clock.advance(by: .seconds(1))
        #expect(await iterator.next() == true)

        recorder.trusted = false
        await clock.waitForSleepers()
        clock.advance(by: .seconds(1))
        #expect(await iterator.next() == false)
        #expect(recorder.prompts.isEmpty)
    }

    /// Polling stops at the timeout and the stream finishes.
    @Test func testTrustPollingStopsAtTimeout() async {
        let recorder = AXRecorder()
        let clock = ManualClock()
        let permission = recorder.permission(clock: clock)
        var iterator = permission.trustChanges(pollEvery: .seconds(1), timeout: .seconds(3)).makeAsyncIterator()

        #expect(await iterator.next() == false)
        for _ in 0 ..< 3 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }

        #expect(await iterator.next() == nil)
        // The initial check plus one per second, and nothing after the timeout.
        #expect(recorder.trustChecks == 4)
        #expect(clock.sleeperCount == 0)
        #expect(recorder.prompts.isEmpty)
    }

    @Test func testCancellingTheConsumerStopsPolling() async {
        let recorder = AXRecorder()
        let clock = ManualClock()
        let permission = recorder.permission(clock: clock)
        let consumer = Task { @MainActor in
            var values: [Bool] = []
            for await value in permission.trustChanges(pollEvery: .seconds(1), timeout: .seconds(120)) {
                values.append(value)
            }
            return values
        }
        await clock.waitForSleepers()
        consumer.cancel()

        #expect(await consumer.value == [false])
        for _ in 0 ..< 1000 where clock.sleeperCount > 0 {
            await Task.yield()
        }
        #expect(clock.sleeperCount == 0)
    }

    @Test func testNotificationAuthorizationMapping() {
        #expect(NotificationAuthorization(.notDetermined) == .notDetermined)
        #expect(NotificationAuthorization(.denied) == .denied)
        #expect(NotificationAuthorization(.authorized) == .authorized)
        #expect(NotificationAuthorization(.provisional) == .authorized)
    }

    @Test func testSpyCountsPromptsByReason() {
        let spy = SpyAccessibilityPermission(trusted: false)
        #expect(spy.isTrusted == false)
        spy.requestSystemPrompt(reason: .userClickedGrantAccess)
        spy.trusted = true
        #expect(spy.isTrusted == true)
        #expect(spy.trustReadCount == 2)
        #expect(spy.promptCount(for: .userClickedGrantAccess) == 1)
        #expect(spy.promptCount(for: .userEnabledAutoPaste) == 0)
    }
}

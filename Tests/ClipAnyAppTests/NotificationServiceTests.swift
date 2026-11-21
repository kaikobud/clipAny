import Carbon.HIToolbox
import ClipPermissions
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// Records authorization requests and deliveries; never reaches
/// `UNUserNotificationCenter`, so no prompt appears and nothing is posted.
@MainActor
final class SpyNotificationCenter: NotificationDelivering {
    var status: NotificationAuthorization
    private(set) var authorizationRequests = 0
    private(set) var statusChecks = 0
    private(set) var delivered: [ClipNotification] = []

    init(status: NotificationAuthorization = .authorized) {
        self.status = status
    }

    func authorizationStatus() async -> NotificationAuthorization {
        statusChecks += 1
        return status
    }

    func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        return status == .authorized
    }

    func deliver(_ notification: ClipNotification) async {
        delivered.append(notification)
    }
}

/// Notifications on copy and select (F-59), through the real composition root with
/// a spy notification centre.
@MainActor
@Suite(.serialized)
struct NotificationServiceTests {
    /// F-59 AC1: with notifications on and permitted, copying "x" posts one
    /// notification whose body is "x"; a long title is cut to 60 characters.
    @Test func testNotifiesOnCopyWhenEnabled() async {
        let spy = SpyNotificationCenter()
        let harness = EnvironmentHarness(notifications: spy)
        await harness.start()
        harness.environment.settings.notificationsEnabled = true

        await harness.copy("x")
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.map(\.body) == ["x"])
        #expect(spy.delivered.first?.title == "Copied")

        let long = String(repeating: "abcdefghij", count: 8)
        await harness.copy(long)
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.last?.body == String(long.prefix(60)) + "…")

        // A re-copy of an existing item (merged) is a recorded copy too.
        await harness.copy("x")
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.count == 3)

        // Images and files show their kind, not data.
        #expect(NotificationService.body(for: Self.summary(.image, title: "")) == "Image")
        #expect(NotificationService.body(for: Self.summary(.file, title: "report.pdf")) == "File")

        // Permitted means authorized: with permission denied, nothing is posted.
        spy.status = .denied
        await harness.copy("after denial")
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.count == 3)
        await harness.tearDown()
    }

    /// F-59 AC1: with the setting off (the default), copying posts nothing.
    @Test func testNoNotificationWhenOff() async {
        let spy = SpyNotificationCenter()
        let harness = EnvironmentHarness(notifications: spy)
        await harness.start()
        #expect(!harness.environment.settings.notificationsEnabled, "off by default")

        await harness.copy("x")
        await harness.openPopup()
        await harness.environment.viewModel.handle(.select(.primary))
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.isEmpty)
        #expect(spy.statusChecks == 0)

        // Turned off again after being on: nothing either.
        harness.environment.settings.notificationsEnabled = true
        harness.environment.settings.notificationsEnabled = false
        await harness.copy("y")
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.isEmpty)
        await harness.tearDown()
    }

    /// Permission is asked for only when the setting turns on: not at launch, not
    /// on a copy, not when it turns off, and each turn-on asks once.
    @Test func testAuthorizationRequestedOnlyWhenEnabled() async {
        let spy = SpyNotificationCenter(status: .notDetermined)
        let harness = EnvironmentHarness(notifications: spy)
        await harness.start()
        await harness.copy("x")
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.authorizationRequests == 0)

        harness.environment.settings.notificationsEnabled = true
        await harness.waitUntil { spy.authorizationRequests == 1 }
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.authorizationRequests == 1)

        // Not yet permitted: a copy posts nothing and asks nothing.
        await harness.copy("y")
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.authorizationRequests == 1)
        #expect(spy.delivered.isEmpty)

        harness.environment.settings.notificationsEnabled = false
        await Self.settle()
        #expect(spy.authorizationRequests == 1)
        harness.environment.settings.notificationsEnabled = true
        await harness.waitUntil { spy.authorizationRequests == 2 }
        #expect(spy.authorizationRequests == 2)
        await harness.tearDown()

        // Launching with the setting already on doesn't ask.
        let onSpy = SpyNotificationCenter()
        let relaunched = EnvironmentHarness(notifications: onSpy)
        relaunched.environment.settings.notificationsEnabled = true
        await relaunched.start()
        await Self.settle()
        #expect(onSpy.authorizationRequests == 0)
        await relaunched.tearDown()
    }

    /// F-59: selecting an item in the popup (↩) posts a notification with its title.
    @Test func testNotifiesOnSelect() async {
        let spy = SpyNotificationCenter()
        let harness = EnvironmentHarness(notifications: spy)
        await harness.start()
        await harness.copy("alpha")
        await harness.copy("beta")
        harness.environment.settings.notificationsEnabled = true
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.isEmpty, "the copies came before the setting was on")

        await harness.openPopup()
        #expect(harness.pressKey(UInt16(kVK_DownArrow), "\u{F701}"))
        await harness.environment.viewModel.handle(.select(.primary))
        await harness.waitUntil { !spy.delivered.isEmpty }
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.map(\.body) == ["alpha"])
        #expect(spy.delivered.first?.title == "Selected from history")
        await harness.tearDown()
    }

    /// NFR-11: a concealed copy (a password manager's) is skipped by the monitor, so
    /// it never notifies; nor do transient and auto-generated copies. Only the
    /// recorded copy around them does.
    @Test func testSkippedConcealedCopyPostsNoNotification() async {
        let spy = SpyNotificationCenter()
        let harness = EnvironmentHarness(notifications: spy)
        await harness.start()
        harness.environment.settings.notificationsEnabled = true

        for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"] {
            let handled = harness.environment.capture.handledEventCount
            _ = harness.pasteboard.copyText("hunter2-secret", extraTypes: [marker])
            await harness.poll()
            await harness.waitUntil { harness.environment.capture.handledEventCount > handled }
            #expect(harness.environment.capture.handledEventCount > handled, "\(marker): seen and skipped")
        }
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.isEmpty)
        #expect(harness.titles.isEmpty, "nothing recorded")

        await harness.copy("public text")
        await harness.environment.notifications.waitUntilIdle()
        #expect(spy.delivered.map(\.body) == ["public text"])
        #expect(!spy.delivered.contains { $0.body.contains("hunter2") })
        await harness.tearDown()
    }

    private static func summary(_ kind: ItemKind, title: String) -> ClipSummary {
        ClipSummary(id: ItemID(1), kind: kind, title: title, firstCopiedAt: .now, lastCopiedAt: .now, byteSize: 1)
    }

    /// Lets observation callbacks and their tasks run.
    private static func settle() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        try? await Task.sleep(for: .milliseconds(50))
    }
}

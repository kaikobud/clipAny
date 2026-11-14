import AppKit
import ClipShared
import Foundation
import Testing
@testable import ClipMonitor

@MainActor
struct SourceAppTests {
    private let safari = AppIdentity(bundleID: "com.apple.Safari", name: "Safari")

    private func snapshot(source: String? = nil) -> PasteboardSnapshot {
        var item = [TypedData(type: PasteboardType.plainText, data: Data("copied".utf8))]
        if let source {
            item.append(TypedData(type: SourceAppResolver.sourceType, data: Data(source.utf8)))
        }
        return PasteboardSnapshot(changeCount: 1, items: [item])
    }

    @Test func testFrontmostAppRecorded() {
        let tracker = FrontmostAppTracker(notificationCenter: NotificationCenter(), initial: nil)
        tracker.publish(safari)
        let resolver = SourceAppResolver { _ in nil }

        // F-32 AC1: copied while Safari was frontmost → the source is Safari.
        #expect(resolver.resolve(snapshot(), frontmost: tracker.current()) == safari)
        #expect(resolver.resolve(snapshot(), frontmost: nil) == nil)
    }

    @Test func testTrackerFollowsActivationNotifications() async {
        let center = NotificationCenter()
        let tracker = FrontmostAppTracker(notificationCenter: center, initial: safari)
        #expect(tracker.current() == safari)
        tracker.start()
        tracker.start() // idempotent

        let app = NSRunningApplication.current
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: app])

        let expected = FrontmostAppTracker.identity(of: app)
        #expect(tracker.current() == expected)
        // Readable from another isolation domain without hopping to main.
        let fromBackground = await Task.detached { tracker.current() }.value
        #expect(fromBackground == expected)

        // A notification without an app is ignored; after stop() nothing changes.
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: nil)
        #expect(tracker.current() == expected)
        tracker.stop()
        tracker.publish(safari)
        center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: app])
        #expect(tracker.current() == safari)
    }

    @Test func testNSPasteboardSourceOverridesFrontmost() {
        let resolver = SourceAppResolver { $0 == "com.apple.TextEdit" ? "TextEdit" : nil }

        // F-32 AC3: the declared source wins over the frontmost app.
        #expect(resolver.resolve(snapshot(source: "com.apple.TextEdit"), frontmost: safari)
            == AppIdentity(bundleID: "com.apple.TextEdit", name: "TextEdit"))
        // An app that isn't installed keeps its bundle id as the name.
        #expect(resolver.resolve(snapshot(source: "com.example.gone"), frontmost: safari)
            == AppIdentity(bundleID: "com.example.gone", name: "com.example.gone"))
        // Declaring the frontmost app keeps the frontmost identity.
        #expect(resolver.resolve(snapshot(source: "com.apple.Safari"), frontmost: safari) == safari)
        // An empty declaration is ignored.
        #expect(resolver.resolve(snapshot(source: " "), frontmost: safari) == safari)
    }

    @Test func testInstalledAppNameUsesLaunchServices() {
        #expect(SourceAppResolver.installedAppName(bundleID: "com.apple.finder") == "Finder")
        #expect(SourceAppResolver.installedAppName(bundleID: "com.example.not-installed-\(UUID().uuidString)") == nil)
    }
}

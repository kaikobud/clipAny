import AppKit
import Testing
@testable import ClipPopupUI

@MainActor
private final class FakeApps: AppActivating {
    var frontmostProcessID: pid_t?
    let ownProcessID: pid_t = 100
    var isOwnAppActive = false
    var activated: [pid_t] = []

    func activate(processID: pid_t) -> Bool {
        activated.append(processID)
        return true
    }
}

@MainActor
struct PreviousAppTrackerTests {
    /// Non-activating panel: clipAny never became active, so nothing is activated.
    @Test func testNoActivationWhenClipAnyStayedInactive() {
        let apps = FakeApps()
        apps.frontmostProcessID = 42
        let tracker = PreviousAppTracker(apps: apps)

        tracker.recordFrontmost()

        #expect(tracker.previousProcessID == 42)
        #expect(tracker.restoreIfNeeded() == false)
        #expect(apps.activated.isEmpty)
    }

    /// F-34 AC1: clipAny became active meanwhile (e.g. Settings), so the previous app is reactivated.
    @Test func testRestoresPreviousAppWhenClipAnyBecameActive() {
        let apps = FakeApps()
        apps.frontmostProcessID = 42
        let tracker = PreviousAppTracker(apps: apps)
        tracker.recordFrontmost()

        apps.isOwnAppActive = true

        #expect(tracker.restoreIfNeeded())
        #expect(apps.activated == [42])
    }

    @Test func testOwnProcessIsNeverRecorded() {
        let apps = FakeApps()
        apps.frontmostProcessID = 100
        apps.isOwnAppActive = true
        let tracker = PreviousAppTracker(apps: apps)

        tracker.recordFrontmost()

        #expect(tracker.previousProcessID == nil)
        #expect(tracker.restoreIfNeeded() == false)
        #expect(apps.activated.isEmpty)
    }

    @Test func testWorkspaceActivationReportsThisProcess() {
        let apps = WorkspaceAppActivation()
        #expect(apps.ownProcessID == ProcessInfo.processInfo.processIdentifier)
        _ = apps.frontmostProcessID
        _ = apps.isOwnAppActive
    }
}

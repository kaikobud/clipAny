import AppKit
import ClipShared
import Testing
@testable import ClipAnyApp

/// The performance signposts inside the composed app (architecture §6, §8; NFR-01, NFR-19).
@MainActor
@Suite(.serialized)
struct LaunchSignpostsTests {
    /// §8 step 6: `popupOpen` begins when the popup opens and ends only after the
    /// first Core Animation commit, i.e. once the run loop has displayed the panel.
    @Test func testPopupOpenEndsAfterFirstCommit() async {
        let recorder = SignpostRecorder()
        let harness = EnvironmentHarness(signposts: recorder.signposter())
        await harness.start()
        await harness.copy("first frame")
        recorder.removeAll()
        var committed = 0
        harness.popup.onOpenCommitted = { committed += 1 }

        harness.popup.open(from: .hotkey)
        #expect(recorder.events(.popupOpen).map(\.phase) == [.begin], "not ended before the run loop commits")
        #expect(committed == 0)
        await harness.waitUntil { committed == 1 }
        #expect(recorder.events(.popupOpen).map(\.phase) == [.begin, .end])
        #expect(recorder.durations(.popupOpen).count == 1)
        #expect(committed == 1)
        await harness.tearDown()
    }

    /// NFR-19: both launch intervals begin together and each ends once: at the status
    /// item, and after the first popup's first commit (not again on later openings).
    @Test func testLaunchIntervalsEndAtStatusItemAndFirstPopup() async {
        let recorder = SignpostRecorder()
        let harness = EnvironmentHarness()
        let launch = LaunchSignposts(signposts: recorder.signposter())
        #expect(recorder.events.map(\.phase) == [.begin, .begin])
        harness.environment.launch = launch

        await harness.start()
        #expect(recorder.events(.launchToStatusItem).map(\.phase) == [.begin, .end])
        #expect(recorder.events(.launchToFirstPopup).map(\.phase) == [.begin])
        launch.statusItemShown()
        #expect(recorder.events(.launchToStatusItem).count == 2, "ends once")

        await harness.copy("launch")
        await harness.openPopup()
        await harness.waitUntil { recorder.events(.launchToFirstPopup).count == 2 }
        #expect(recorder.events(.launchToFirstPopup).map(\.phase) == [.begin, .end])
        harness.popup.close(reason: .escape)
        await harness.openPopup()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(recorder.events(.launchToFirstPopup).count == 2, "later openings end nothing")
        await harness.tearDown()
    }
}

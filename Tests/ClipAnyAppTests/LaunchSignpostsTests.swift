import AppKit
import ClipHistory
import ClipShared
import Foundation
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

    /// NFR-19 (T-080): `-ClipAnyOpenPopupOnLaunch` (DEBUG UI-test mode only) opens the
    /// popup as soon as the hotkeys exist, before the store is ready (T-038), in the
    /// loading state, and marks once that first commit and the one that first lists
    /// the history, each with what it showed.
    @Test func testOpenPopupOnLaunchOpensBeforeStoreAndMarksHistory() async throws {
        let gate = LaunchGate()
        let marks = MarkRecorder()
        let harness = EnvironmentHarness(
            openStore: {
                await gate.wait()
                let store = try HistoryStore.inMemory()
                _ = try await store.insertManualText("launch item", at: Date())
                return store
            },
            configure: { dependencies in
                dependencies.opensPopupOnLaunch = true
                dependencies.launchMark = { marks.names.append($0) }
                dependencies.launchValue = { marks.values[$0] = $1 }
            }
        )
        harness.launch()
        #expect(harness.popup.isOpen, "open before the store is ready")
        #expect(harness.environment.viewModel.rows.isEmpty)
        #expect(harness.environment.viewModel.listState == .loading)
        #expect(marks.values == ["historySize": harness.environment.settings.historySize])
        await harness.waitUntil { !marks.names.isEmpty }
        #expect(marks.names == ["firstPopup.loading"], "the first commit shows the loading state")

        await gate.open()
        await harness.environment.waitUntilReady()
        await harness.waitUntil { marks.names.count == 2 }
        #expect(marks.names == ["firstPopup.loading", "history.items"])
        #expect(marks.values["rows"] == 1)
        #expect(harness.titles == ["launch item"])
        await harness.copy("later")
        try? await Task.sleep(for: .milliseconds(100))
        #expect(marks.names.count == 2, "each marked once")

        let options = ["-ClipAnyUITestMode", "YES", "-ClipAnyOpenPopupOnLaunch", "YES"]
        #expect(try #require(DebugLaunchConfiguration.current(arguments: options, environment: [:])).dependencies().opensPopupOnLaunch)
        #expect(try #require(DebugLaunchConfiguration.current(arguments: ["-ClipAnyUITestMode", "YES"], environment: [:]))
            .dependencies().opensPopupOnLaunch == false)
        await harness.tearDown()
    }

    /// NFR-19 (T-080): the DEBUG launch log (UI-test mode with the variable only)
    /// writes `exec`, the launch intervals and marks, in milliseconds since the
    /// process started, in order.
    @Test func testLaunchSignpostLogWritesTimesSinceExec() throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let url = directory.url.appendingPathComponent("launch.log")
        let environment = [LaunchSignpostLog.environmentKey: url.path]
        #expect(LaunchSignpostLog.current(arguments: [], environment: environment) == nil, "only in UI-test mode")
        #expect(LaunchSignpostLog.current(arguments: ["-ClipAnyUITestMode", "YES"], environment: [:]) == nil)
        let log = try #require(LaunchSignpostLog.current(arguments: ["-ClipAnyUITestMode", "YES"], environment: environment))

        log.start()
        let launch = LaunchSignposts(signposts: log.signposter())
        launch.statusItemShown()
        launch.popupCommitted()
        log.mark("history.items")
        log.value("rows", 3)

        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map { $0.split(separator: " ") }
        #expect(lines.map { $0.dropLast().joined(separator: " ") } == [
            "exec", "launchToStatusItem begin", "launchToFirstPopup begin",
            "launchToStatusItem end", "launchToFirstPopup end", "mark history.items", "value rows",
        ])
        #expect(lines.last?.last == "3")
        let times = lines.dropLast().compactMap { $0.last.flatMap { Double($0) } }
        #expect(times.count == 6)
        #expect(times == times.sorted())
        #expect((times.first ?? 0) > 0, "the process started before the log")
    }
}

/// Holds the store's opening until the test opens it.
private actor LaunchGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// The launch milestones marked, in order.
@MainActor
private final class MarkRecorder {
    var names: [String] = []
    var values: [String: Int] = [:]
}

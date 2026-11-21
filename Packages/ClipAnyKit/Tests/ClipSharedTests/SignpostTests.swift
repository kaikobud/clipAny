import ClipShared
import ClipTestSupport
import Testing

/// The performance signposts (architecture §6; NFR-01, NFR-02, NFR-19).
struct SignpostTests {
    /// Every interval the architecture names is emitted through `OSSignposter` in the
    /// bundle identifier's `perf` category, as a begin followed by its end. The
    /// observer sees only the interval and the time (no item content).
    @Test func testIntervalsEmitted() {
        #expect(PerfInterval.allCases.map(\.rawValue) == [
            "popupOpen", "searchKeystroke", "record", "launchToStatusItem", "launchToFirstPopup",
        ])
        let recorder = SignpostRecorder()
        let config = AppConfig(bundleIdentifier: "org.example.perf", productName: "Perf")
        let signposts = recorder.signposter(config: config)
        #expect(signposts.subsystem == "org.example.perf")
        #expect(signposts.category == "perf")
        #expect(signposts.category == Log.identity(.perf).category)
        #expect(PerfSignposter().subsystem == AppConfig.current.bundleIdentifier)

        for interval in PerfInterval.allCases {
            let token = signposts.begin(interval)
            #expect(token.interval == interval)
            let duration = signposts.end(token)
            #expect(duration >= .zero)
        }

        let events = recorder.events
        #expect(events.count == PerfInterval.allCases.count * 2)
        for (offset, interval) in PerfInterval.allCases.enumerated() {
            let begin = events[offset * 2]
            let end = events[offset * 2 + 1]
            #expect(begin.interval == interval && begin.phase == .begin)
            #expect(end.interval == interval && end.phase == .end)
            #expect(end.time >= begin.time)
        }
        // Overlapping intervals of the same kind end independently.
        let first = signposts.begin(.record)
        let second = signposts.begin(.record)
        signposts.end(second)
        signposts.end(first)
        #expect(recorder.events.suffix(4).map(\.phase) == [.begin, .begin, .end, .end])
        #expect(recorder.durations(.record).count == 3)
    }
}

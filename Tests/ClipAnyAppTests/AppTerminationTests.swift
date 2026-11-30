import Testing
@testable import ClipAnyApp

/// T-117 (D-1): the production quit hook starts `NSApp.terminate` from the run loop,
/// never inside the main-actor job that asked for it. Inside that job AppKit's wait
/// for `applicationShouldTerminate`'s late reply can't run the main-actor task that
/// sends the reply, and the app hangs.
@MainActor
struct AppTerminationTests {
    @MainActor
    private final class Counter {
        var value = 0
    }

    /// Asked from inside a main-actor task (as the footer's Quit and Erase all data
    /// do), the request returns first; the terminate runs once, after the run loop turns.
    @Test func testRequestDoesNotTerminateSynchronously() async throws {
        let calls = Counter()
        let duringRequest = await Task { @MainActor in
            AppTermination.request(terminate: { calls.value += 1 })
            return calls.value
        }.value
        #expect(duringRequest == 0)

        for _ in 0 ..< 200 where calls.value == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(calls.value == 1)
        try await Task.sleep(for: .milliseconds(50))
        #expect(calls.value == 1)
    }
}

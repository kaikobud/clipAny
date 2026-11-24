import ClipHistory
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipMonitor

private struct RecordFailure: DiskFullReporting {
    let isDiskFull: Bool
}

/// Throws its failure while it is set, else records into the store.
private actor FailingRecorder: ClipRecording {
    let store: HistoryStore
    private(set) var attempts = 0
    private var failure: RecordFailure?

    init(_ store: HistoryStore, failing failure: RecordFailure?) {
        self.store = store
        self.failure = failure
    }

    func recover() {
        failure = nil
    }

    func record(_ clip: NewClip, policy: RetentionPolicy) async throws -> RecordOutcome {
        attempts += 1
        if let failure {
            throw failure
        }
        return try await store.record(clip, policy: policy)
    }

    func touch(_ id: ItemID, at date: Date) async throws {
        try await store.touch(id, at: date)
    }

    func forget(_ id: ItemID) async throws {
        try await store.forget(id)
    }

    func setOCRText(_ text: String, for id: ItemID) async throws {
        try await store.setOCRText(text, for: id)
    }
}

/// Records that fail (EC-34).
extension ClipboardMonitorTests {
    /// A full disk is reported, without content, and the monitor goes on: the next copy
    /// that can be stored is recorded.
    @Test func testDiskFullEmitsEventAndMonitorContinues() async throws {
        let store = try HistoryStore.inMemory()
        let recorder = FailingRecorder(store, failing: .init(isDiskFull: true))
        let harness = try MonitorHarness(store: store, recorder: recorder)
        await harness.monitor.start()

        for text in ["lost", "lost too"] {
            harness.fake.copyText(text)
            await harness.advance(.milliseconds(500))
            #expect(await harness.nextEvent() == .diskFull)
        }
        #expect(await harness.monitor.isRunning)

        await recorder.recover()
        harness.fake.copyText("saved")
        await harness.advance(.milliseconds(500))
        guard case .recorded = await harness.nextEvent() else {
            Issue.record("the copy after the failures was not recorded")
            return
        }
        #expect(try await harness.titles() == ["saved"])
        await harness.monitor.stop()
    }

    @Test func testOtherRecordFailureIsLoggedOnly() async throws {
        let store = try HistoryStore.inMemory()
        let recorder = FailingRecorder(store, failing: .init(isDiskFull: false))
        let harness = try MonitorHarness(store: store, recorder: recorder)
        await harness.monitor.start()
        harness.fake.copyText("lost")
        await harness.advance(.milliseconds(500))
        #expect(await recorder.attempts == 1)

        await recorder.recover()
        harness.fake.copyText("saved")
        await harness.advance(.milliseconds(500))
        guard case .recorded = await harness.nextEvent() else {
            Issue.record("the failure emitted an event")
            return
        }
        await harness.monitor.stop()
    }
}

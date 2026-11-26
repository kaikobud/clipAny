import ClipSearch
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import os
import Testing
@testable import ClipPopupUI

/// A view model over a history that isn't available until ``deliverHistory()``, as
/// `HistoryGateway` is before the store opens.
@MainActor
final class LoadingHarness {
    let history: FakeHistory
    let gated: GatedHistory
    let index = SearchIndex()
    let actions = SpyActions()
    let clock = ManualClock()
    let viewModel: PopupViewModel
    private let indexed: Bool
    private let suiteName = "test-\(UUID().uuidString)"

    init(_ summaries: [ClipSummary], indexed: Bool = true) {
        history = FakeHistory(summaries)
        gated = GatedHistory(history)
        self.indexed = indexed
        viewModel = PopupViewModel(
            reader: gated,
            editor: gated,
            search: index,
            settings: SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults()),
            actions: actions,
            clock: clock
        )
    }

    deinit {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }

    /// The store opens: the history reaches the view model.
    func deliverHistory() async {
        if indexed {
            await index.replaceAll(history.searchDocuments())
        }
        gated.open()
        await settle()
    }

    /// Waits until the view model sleeps before its next try.
    func waitForRetry() async {
        for _ in 0 ..< 200 where clock.sleeperCount == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(clock.sleeperCount == 1)
    }

    /// Lets the observation, searches and any waiting command run.
    func settle() async {
        for _ in 0 ..< 10 {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

/// Every call waits until ``open()``, then goes to the real fake.
final class GatedHistory: HistoryReading, HistoryEditing, Sendable {
    private let base: FakeHistory
    private let state = OSAllocatedUnfairLock<(isOpen: Bool, waiters: [CheckedContinuation<Void, Never>])>(initialState: (false, []))

    init(_ base: FakeHistory) {
        self.base = base
    }

    func open() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.isOpen = true
            defer { state.waiters = [] }
            return state.waiters
        }
        waiters.forEach { $0.resume() }
    }

    private func ready() async -> FakeHistory {
        await withCheckedContinuation { continuation in
            let isOpen = state.withLock { state -> Bool in
                if !state.isOpen {
                    state.waiters.append(continuation)
                }
                return state.isOpen
            }
            if isOpen {
                continuation.resume()
            }
        }
        return base
    }

    func summaryChanges(sort: ClipShared.SortOrder) -> AsyncThrowingStream<[ClipSummary], any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [ClipSummary].self, throwing: (any Error).self)
        let task = Task {
            do {
                for try await summaries in await ready().summaryChanges(sort: sort) {
                    continuation.yield(summaries)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    func summaries(sort: ClipShared.SortOrder) async throws -> [ClipSummary] {
        await ready().summaries(sort: sort)
    }

    func content(for id: ItemID) async throws -> ClipContent {
        try await ready().content(for: id)
    }

    func searchDocuments() async throws -> [SearchDocument] {
        await ready().searchDocuments()
    }

    func summary(
        at position: Int,
        sort: ClipShared.SortOrder
    ) async throws -> ClipSummary? {
        await ready().summary(at: position, sort: sort)
    }

    func databaseSizeBytes() async throws -> Int64 {
        await ready().databaseSizeBytes()
    }

    func delete(_ ids: [ItemID]) async throws {
        await ready().delete(ids)
    }

    func clear(_ scope: ClearScope) async throws -> Int {
        await ready().clear(scope)
    }

    func setPinned(_ pinned: Bool, for id: ItemID, key: PinKey?) async throws {
        try await ready().setPinned(pinned, for: id, key: key)
    }

    func pin(_ id: ItemID) async throws -> PinKey? {
        try await ready().pin(id)
    }

    func setPinKey(_ key: PinKey?, for id: ItemID) async throws {
        try await ready().setPinKey(key, for: id)
    }

    func setCustomTitle(_ title: String?, for id: ItemID) async throws {
        try await ready().setCustomTitle(title, for: id)
    }

    func setProtected(_ protected: Bool, for id: ItemID) async throws {
        try await ready().setProtected(protected, for: id)
    }

    func setExpiry(_ date: Date?, for id: ItemID) async throws {
        try await ready().setExpiry(date, for: id)
    }

    func movePin(_ id: ItemID, to index: Int) async throws {
        try await ready().movePin(id, to: index)
    }

    func replaceText(_ text: String, for id: ItemID) async throws {
        try await ready().replaceText(text, for: id)
    }

    func insertManualText(_ text: String, at date: Date) async throws -> ItemID {
        await ready().insertManualText(text, at: date)
    }

    func insertManualText(_ text: String, at date: Date, policy: RetentionPolicy) async throws -> RecordOutcome {
        await ready().insertManualText(text, at: date, policy: policy)
    }

    func applyRetention(_ policy: RetentionPolicy) async throws -> [ItemID] {
        await ready().applyRetention(policy)
    }

    func addToSnippets(_ id: ItemID) async throws {
        try await ready().addToSnippets(id)
    }

    func insertSnippet(_ text: String, at date: Date) async throws -> ItemID {
        try await ready().insertSnippet(text, at: date)
    }
}

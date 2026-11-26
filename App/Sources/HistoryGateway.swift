import ClipShared
import Foundation
import os

/// The history the UI talks to, before and after the store opens (architecture §3.12,
/// NFR-19). The status item and hotkey come up before the database; the popup's view
/// model is created at once over this gateway. Calls wait until ``attach(_:)`` hands
/// over the opened store, then go straight to it.
final class HistoryGateway: HistoryReading, HistoryEditing, Sendable {
    typealias Store = any HistoryEditing & HistoryReading

    /// Items removed through the UI (delete, clear). Capture cancels their OCR (F-18).
    enum Removal: Sendable, Equatable {
        case items([ItemID])
        case cleared(ClearScope)
    }

    /// Every successful delete and clear, for one consumer (`CaptureCoordinator`).
    let removals: AsyncStream<Removal>
    private let removalContinuation: AsyncStream<Removal>.Continuation

    /// An item's time to live changed (F-63), for one consumer (the expiry sweeper).
    let expiryChanges: AsyncStream<Void>
    private let expiryContinuation: AsyncStream<Void>.Continuation

    init() {
        (removals, removalContinuation) = AsyncStream.makeStream(of: Removal.self)
        (expiryChanges, expiryContinuation) = AsyncStream.makeStream(of: Void.self)
    }

    private struct State {
        var store: Store?
        var waiters: [CheckedContinuation<Store, Never>] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Hands over the opened store and releases every waiting call.
    func attach(_ store: Store) {
        let waiters = state.withLock { state -> [CheckedContinuation<Store, Never>] in
            state.store = store
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters {
            waiter.resume(returning: store)
        }
    }

    var isAttached: Bool {
        state.withLock { $0.store != nil }
    }

    private func store() async -> Store {
        if let store = state.withLock({ $0.store }) {
            return store
        }
        return await withCheckedContinuation { continuation in
            let ready = state.withLock { state -> Store? in
                if let store = state.store {
                    return store
                }
                state.waiters.append(continuation)
                return nil
            }
            if let ready {
                continuation.resume(returning: ready)
            }
        }
    }

    // MARK: HistoryReading

    func summaries(sort: ClipShared.SortOrder) async throws -> [ClipSummary] {
        try await store().summaries(sort: sort)
    }

    func summaryChanges(sort: ClipShared.SortOrder) -> AsyncThrowingStream<[ClipSummary], any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [ClipSummary].self, throwing: (any Error).self)
        let task = Task {
            do {
                for try await summaries in await store().summaryChanges(sort: sort) {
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

    func content(for id: ItemID) async throws -> ClipContent {
        try await store().content(for: id)
    }

    func searchDocuments() async throws -> [SearchDocument] {
        try await store().searchDocuments()
    }

    func summary(at position: Int, sort: ClipShared.SortOrder) async throws -> ClipSummary? {
        try await store().summary(at: position, sort: sort)
    }

    func databaseSizeBytes() async throws -> Int64 {
        try await store().databaseSizeBytes()
    }

    // MARK: HistoryEditing

    func delete(_ ids: [ItemID]) async throws {
        try await store().delete(ids)
        removalContinuation.yield(.items(ids))
    }

    func clear(_ scope: ClearScope) async throws -> Int {
        let removed = try await store().clear(scope)
        removalContinuation.yield(.cleared(scope))
        return removed
    }

    func setPinned(_ pinned: Bool, for id: ItemID, key: PinKey?) async throws {
        try await store().setPinned(pinned, for: id, key: key)
    }

    func pin(_ id: ItemID) async throws -> PinKey? {
        try await store().pin(id)
    }

    func setPinKey(_ key: PinKey?, for id: ItemID) async throws {
        try await store().setPinKey(key, for: id)
    }

    func setCustomTitle(_ title: String?, for id: ItemID) async throws {
        try await store().setCustomTitle(title, for: id)
    }

    func setProtected(_ protected: Bool, for id: ItemID) async throws {
        try await store().setProtected(protected, for: id)
    }

    func setExpiry(_ date: Date?, for id: ItemID) async throws {
        try await store().setExpiry(date, for: id)
        expiryContinuation.yield()
    }

    func movePin(_ id: ItemID, to index: Int) async throws {
        try await store().movePin(id, to: index)
    }

    func replaceText(_ text: String, for id: ItemID) async throws {
        try await store().replaceText(text, for: id)
    }

    func insertManualText(_ text: String, at date: Date) async throws -> ItemID {
        try await store().insertManualText(text, at: date)
    }

    /// F-58. Items the size limit evicted go to `removals`, like a delete.
    func insertManualText(_ text: String, at date: Date, policy: RetentionPolicy) async throws -> RecordOutcome {
        let outcome = try await store().insertManualText(text, at: date, policy: policy)
        if !outcome.evicted.isEmpty {
            removalContinuation.yield(.items(outcome.evicted))
        }
        return outcome
    }

    func applyRetention(_ policy: RetentionPolicy) async throws -> [ItemID] {
        try await store().applyRetention(policy)
    }

    /// F-64.
    func addToSnippets(_ id: ItemID) async throws {
        try await store().addToSnippets(id)
    }

    /// F-64.
    @discardableResult
    func insertSnippet(_ text: String, at date: Date) async throws -> ItemID {
        try await store().insertSnippet(text, at: date)
    }
}

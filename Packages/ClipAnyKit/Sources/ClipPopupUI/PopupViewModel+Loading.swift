import ClipHotkeys
import ClipSettings
import ClipShared
import Observation
import os

/// The popup before the history has loaded (NFR-19): it opens at once and says that
/// the history is loading, never that there is none.
public extension PopupViewModel {
    var listState: PopupListState {
        if isLoading {
            return observationFailed ? .unavailable : .loading
        }
        if !rows.isEmpty {
            return .items
        }
        guard query.isEmpty else { return .noResults }
        return showsSnippets ? .emptySnippets : .emptyHistory
    }

    /// A non-empty query that matches nothing (never while the history is loading).
    var noResults: Bool {
        listState == .noResults
    }

    /// No summaries have arrived yet, or the shown query hasn't been searched yet
    /// because the search index is still being built.
    var isLoading: Bool {
        !hasLoadedHistory || queryAwaitsIndex
    }

    /// The search index is about to be built for the first time (at launch). Until
    /// ``searchIndexDidBuild()`` a query is kept, not searched: an index without
    /// documents would answer "No results".
    func searchIndexWillBuild() {
        isSearchIndexBuilt = false
    }

    /// A query typed meanwhile applies now.
    func searchIndexDidBuild() {
        isSearchIndexBuilt = true
        if !query.isEmpty {
            runSearch(selecting: .first)
        }
    }
}

extension PopupViewModel {
    /// Follows the summaries in the current sort order (F-36), replacing any previous
    /// subscription. When that fails it is tried again after 1 s, then after twice as
    /// long each time, up to a minute; opening the popup tries at once.
    func subscribe() {
        observation?.cancel()
        let sort = settings.sortOrder
        let first = reader.summaryChanges(sort: sort)
        let clock = clock
        observation = Task { [weak self] in
            var stream = first
            var delay = Duration.seconds(1)
            while true {
                do {
                    for try await summaries in stream {
                        self?.apply(summaries)
                        delay = .seconds(1)
                    }
                    return
                } catch {
                    guard !Task.isCancelled, !(error is CancellationError) else { return }
                    self?.observationDidFail(error)
                }
                do {
                    try await clock.sleep(for: delay)
                } catch {
                    return
                }
                guard let next = self?.reader.summaryChanges(sort: sort) else { return }
                stream = next
                delay = min(delay * 2, .seconds(60))
            }
        }
    }

    private func observationDidFail(_ error: any Error) {
        observationFailed = true
        logger.error("summary observation failed, trying again: \(String(describing: error), privacy: .public)")
    }

    /// Whether `command` acts on the history. While it is loading these do nothing,
    /// decided when the key is pressed: nothing is queued for when the history arrives.
    static func actsOnHistory(_ command: PopupCommand) -> Bool {
        switch command {
        case .select, .quickSelect, .pin, .deleteSelected, .togglePinSelected, .toggleProtectSelected, .clear: true
        default: false
        }
    }
}

extension PopupViewModel {
    /// F-36: a new sort order in Settings re-subscribes, so the list (and a shown
    /// search's rows) reorder live; the selection stays on the same item (EC-30).
    func observeSortOrder(generation: Int) {
        _ = withObservationTracking {
            settings.sortOrder
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.sortOrderDidChange(generation: generation)
            }
        }
    }

    /// A method, not the body inline: Swift 6.1 rejects implicit `self` in a
    /// `[weak self]` Task inside another `[weak self]` closure (T-116).
    private func sortOrderDidChange(generation: Int) {
        guard settingsGeneration == generation, observation != nil else { return }
        observeSortOrder(generation: generation)
        subscribe()
    }
}

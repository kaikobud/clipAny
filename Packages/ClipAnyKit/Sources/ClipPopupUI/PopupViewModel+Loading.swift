import ClipHotkeys
import ClipShared

/// The popup before the history has loaded (NFR-19): it opens at once and says that
/// the history is loading, never that there is none.
public extension PopupViewModel {
    var listState: PopupListState {
        if isLoading {
            return .loading
        }
        if !rows.isEmpty {
            return .items
        }
        return query.isEmpty ? .emptyHistory : .noResults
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
    /// Whether `command` acts on the history. While it is loading these do nothing,
    /// decided when the key is pressed: nothing is queued for when the history arrives.
    static func actsOnHistory(_ command: PopupCommand) -> Bool {
        switch command {
        case .select, .quickSelect, .pin, .deleteSelected, .togglePinSelected, .clear: true
        default: false
        }
    }
}

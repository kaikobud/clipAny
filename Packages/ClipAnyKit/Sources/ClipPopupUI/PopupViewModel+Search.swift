import ClipSearch
import ClipSettings
import ClipShared
import Foundation
import Observation

/// Searching (F-14, F-15; architecture §9).
///
/// - The mode comes from `SettingsStore.searchMode` (default Exact). Changing it in
///   Settings while a query is shown searches that query again.
/// - Every query change cancels the search in flight; only the latest result is
///   applied.
/// - Ordering follows I-08: the pin grouping is kept (F-27); within a group Exact
///   and Regex keep the active sort, and Fuzzy orders by score. Mixed hits carry the
///   score of the stage that produced them (0 for its exact and regex stages), so
///   ranking them by score orders fuzzy-stage hits by score and leaves the others in
///   sort order.
/// - An invalid regular expression gives no hits, so the list shows the "no
///   results" state (F-15 AC4).
extension PopupViewModel {
    /// The engine the current setting selects.
    public var searchMode: SearchMode {
        SearchMode(rawValue: settings.searchMode.rawValue) ?? .exact
    }

    /// Whether rows are ranked by score within their group (I-08).
    var ranksByScore: Bool {
        searchMode == .fuzzy || searchMode == .mixed
    }

    func queryDidChange() {
        pendingSearch?.cancel()
        if query.isEmpty {
            pendingSearch = nil
            hits = nil
            queryAwaitsIndex = false
            rebuild(selecting: .first)
        } else {
            runSearch(selecting: .first)
        }
    }

    func runSearch(selecting policy: SelectionPolicy) {
        pendingSearch?.cancel()
        guard isSearchIndexBuilt else {
            // At launch (NFR-19): searched by `searchIndexDidBuild()`.
            pendingSearch = nil
            hits = [:]
            queryAwaitsIndex = true
            rebuild(selecting: policy)
            return
        }
        let query = query
        let mode = searchMode
        let search = search
        let signposts = signposts
        // NFR-02: from the query change until its rows are rebuilt (or it is replaced).
        let interval = signposts.begin(.searchKeystroke)
        pendingSearch = Task { [weak self] in
            defer { signposts.end(interval) }
            do {
                // Replaced before it started: don't reach the index at all.
                try Task.checkCancellation()
                let found = try await search.search(query, mode: mode)
                guard let self, !Task.isCancelled, self.query == query, searchMode == mode else { return }
                hits = Dictionary(found.map { ($0.id, $0) }) { first, _ in first }
                queryAwaitsIndex = false
                rebuild(selecting: policy)
            } catch {
                // CancellationError only: a newer keystroke replaced this search.
            }
        }
    }

    /// Follows the search-mode setting while started (one registration per change).
    func observeSearchMode(generation: Int) {
        _ = withObservationTracking {
            settings.searchMode
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.searchModeSettingDidChange(generation: generation)
            }
        }
    }

    /// A method, not the body inline: Swift 6.1 rejects implicit `self` in a
    /// `[weak self]` Task inside another `[weak self]` closure (T-116).
    private func searchModeSettingDidChange(generation: Int) {
        guard settingsGeneration == generation else { return }
        observeSearchMode(generation: generation)
        searchModeDidChange()
    }

    /// A new mode: the shown query is searched again with it (the first row is
    /// selected, as for a new query).
    private func searchModeDidChange() {
        guard !query.isEmpty else { return }
        runSearch(selecting: .first)
    }

    /// F-29 AC2: an edited pin was saved and indexed; a shown search runs again, so
    /// it matches the new text.
    func previewDidEditContent() {
        if !query.isEmpty {
            runSearch(selecting: .keep)
        }
    }

    /// F-58: ↩ when a non-blank query matches nothing adds the query as a new text
    /// item, item 1, through the store's record path (`insertManualText(_:at:policy:)`:
    /// merged into an identical item, the history size limit applied), indexes it,
    /// and selects it with the same gesture, so the app copies (or pastes) it like
    /// any item. That write is clipAny's own (EC-25): the monitor only touches the
    /// item, it isn't recorded twice. A whitespace-only query does nothing, nor does
    /// one over the maximum item size when oversized copies are skipped (F-66).
    func createItemFromQuery(_ gesture: SelectGesture) async {
        // The search for the latest keystroke decides whether anything matches.
        await pendingSearch?.value
        let text = query
        guard rows.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let rules = settings.captureRules
        if rules.oversizeBehaviour == .skip, let limit = rules.maxItemBytes, Int64(text.utf8.count) > limit {
            logger.notice("typed item over the maximum item size: not stored")
            return
        }
        let outcome: RecordOutcome
        do {
            outcome = try await editor.insertManualText(text, at: Date(), policy: rules.retention)
        } catch {
            logger.error("creating an item from the search text failed: \(String(describing: error), privacy: .public)")
            return
        }
        await search.upsert(SearchDocument(
            id: outcome.id,
            title: TitleSanitizer.title(from: text),
            text: String(text.prefix(NewClip.searchTextLimit)),
            ocrText: nil
        ))
        if !outcome.evicted.isEmpty {
            await search.remove(Set(outcome.evicted))
        }
        await actions?.select(outcome.id, gesture: gesture)
    }

    /// ⌃W (F-17 AC1): trailing whitespace, then the word before it.
    static func deletingWordBackward(_ text: String) -> String {
        var result = Substring(text)
        while let last = result.last, last.isWhitespace {
            result.removeLast()
        }
        while let last = result.last, !last.isWhitespace {
            result.removeLast()
        }
        return String(result)
    }
}

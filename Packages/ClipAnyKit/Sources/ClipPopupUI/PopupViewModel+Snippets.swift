import ClipShared

/// F-64: snippets are kept apart from the history. The list shows the history; ⌘0
/// shows the snippets alone, and ⌘0 again goes back. Pins stay with the history, and a
/// snippet can't be pinned or protected (it is never evicted or cleared anyway).
extension PopupViewModel {
    /// What the list shows: the history, or the snippets.
    var shownSummaries: [ClipSummary] {
        let collection: ItemCollection = showsSnippets ? .snippet : .history
        return summaries.filter { $0.collection == collection }
    }

    /// ⌘0 (AC2): switches between the history and the snippets; the first row is selected.
    func toggleSnippets() {
        showsSnippets.toggle()
        rebuild(selecting: .first)
    }
}

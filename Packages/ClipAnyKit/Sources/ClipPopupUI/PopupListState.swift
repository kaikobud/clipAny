import Foundation

/// What the popup's list area shows.
public enum PopupListState: String, Sendable, Equatable, CaseIterable {
    /// The history hasn't arrived yet (the store is still opening or being checked),
    /// or a query typed meanwhile hasn't been searched yet (NFR-19).
    case loading
    /// The history can't be read; the popup keeps trying.
    case unavailable
    /// The history is loaded and has no item.
    case emptyHistory
    /// ⌘0 shows the snippets, and there are none (F-64).
    case emptySnippets
    /// The history is loaded and the query matches no item.
    case noResults
    case items

    /// The message in place of the list; `nil` for ``items``. It is also what
    /// VoiceOver reads there.
    public var message: String? {
        switch self {
        case .loading:
            String(localized: "Loading history…", comment: "Popup: the history is still being opened after launch. Also read by VoiceOver.")
        case .unavailable:
            String(
                localized: "The history can’t be read. Trying again…",
                comment: "Popup: reading the history failed; it is tried again by itself. Also read by VoiceOver."
            )
        case .emptyHistory:
            String(localized: "No history yet. Copy something to see it here.", comment: "Popup: the history is empty.")
        case .emptySnippets:
            String(
                localized: "No snippets yet. Add one in Settings › Pins, or from an item’s preview. ⌘0 shows the history.",
                comment: "Popup: the snippets view (⌘0) is empty (F-64)."
            )
        case .noResults:
            String(localized: "No results", comment: "Popup: the search matches no item.")
        case .items:
            nil
        }
    }

    /// The message's accessibility identifier.
    var identifier: String {
        self == .loading ? "loadingHistory" : rawValue
    }
}

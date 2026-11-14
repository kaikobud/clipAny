import ClipShared

/// F-15 search modes. Raw values match `ClipSettings.SearchModeSetting`.
public enum SearchMode: String, Sendable, CaseIterable {
    case exact, fuzzy, regex, mixed
}

/// One matching algorithm (ADR-0005). Engines are `Sendable` values that run in
/// the caller's task, off the main actor.
public protocol SearchEngine: Sendable {
    /// Returns hits in document order (stable); engines that score set `score`.
    /// Throws `CancellationError` only, checked at least every 64 documents.
    func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit]
}

/// The search index the popup talks to (architecture §3.5).
public protocol SearchServing: Sendable {
    func replaceAll(_ docs: [SearchDocument]) async
    func upsert(_ doc: SearchDocument) async
    func remove(_ ids: Set<ItemID>) async
    /// Throws `CancellationError` only: when the caller is cancelled, or a newer
    /// search (the next keystroke) replaced this one.
    func search(_ query: String, mode: SearchMode) async throws -> [SearchHit]
}

/// How often engines check for cancellation (ADR-0005).
enum SearchCancellation {
    static let stride = 64
}

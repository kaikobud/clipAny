import ClipShared

/// The in-memory search index (ADR-0005, architecture §9).
///
/// - Holds `SearchDocument`s with text and OCR text capped at ``textCap``
///   characters (NFR-06); never any blob.
/// - Each search runs its engine in a child task off this actor. A new search
///   cancels the one in flight, whose caller gets `CancellationError` (one
///   keystroke replaces the previous one). A search whose caller is already
///   cancelled throws at once and leaves the one in flight alone.
/// - Incremental narrowing: when an Exact or Fuzzy query extends the previous one
///   and the documents haven't changed, only the previous hits are searched.
public actor SearchIndex: SearchServing {
    public let textCap: Int
    private let engineForMode: @Sendable (SearchMode) -> any SearchEngine
    private var documents: [SearchDocument] = []
    /// Bumped by every change to `documents`; a result is reused for narrowing only
    /// if it was computed on the same revision.
    private var revision = 0
    private var last: LastResult?
    private var inFlight: Task<[SearchHit], any Error>?
    private var generation = 0

    /// The previous completed search, kept for incremental narrowing.
    private struct LastResult {
        let query: String
        let mode: SearchMode
        let revision: Int
        let hits: [SearchHit]
    }

    /// - Parameter engine: the engine per mode (tests inject spies).
    public init(
        textCap: Int = NewClip.searchTextLimit,
        engine: @escaping @Sendable (SearchMode) -> any SearchEngine = SearchIndex.standardEngine(for:)
    ) {
        self.textCap = textCap
        engineForMode = engine
    }

    /// The production engine for each mode.
    public static func standardEngine(for mode: SearchMode) -> any SearchEngine {
        switch mode {
        case .exact:
            ExactSearchEngine()
        case .fuzzy:
            FuzzySearchEngine()
        case .regex:
            RegexSearchEngine()
        case .mixed:
            MixedSearchEngine()
        }
    }

    /// The indexed documents, in index order.
    public var allDocuments: [SearchDocument] {
        documents
    }

    // MARK: Updates

    public func replaceAll(_ docs: [SearchDocument]) {
        // Builds exact search's case table here, off the main actor, rather than in
        // the first non-ASCII keystroke (NFR-02).
        CaseRelations.warmUp()
        documents = docs.map(capped)
        didChange()
    }

    /// Replaces the document with the same id in place, or appends a new one.
    public func upsert(_ doc: SearchDocument) {
        let document = capped(doc)
        if let index = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[index] = document
        } else {
            documents.append(document)
        }
        didChange()
    }

    public func remove(_ ids: Set<ItemID>) {
        documents.removeAll { ids.contains($0.id) }
        didChange()
    }

    private func didChange() {
        revision &+= 1
        last = nil
    }

    private func capped(_ doc: SearchDocument) -> SearchDocument {
        SearchDocument(
            id: doc.id,
            title: doc.title,
            text: Self.prefix(doc.text, textCap),
            ocrText: doc.ocrText.map { Self.prefix($0, textCap) }
        )
    }

    private static func prefix(_ text: String, _ cap: Int) -> String {
        guard let end = text.index(text.startIndex, offsetBy: cap, limitedBy: text.endIndex), end < text.endIndex else {
            return text
        }
        return String(text[..<end])
    }

    // MARK: Search

    /// An empty query lists every document (F-14 AC3).
    public func search(_ query: String, mode: SearchMode) async throws -> [SearchHit] {
        // A caller that was already cancelled (an older keystroke whose task only now
        // reached the index) must not cancel the newer search in flight.
        try Task.checkCancellation()
        inFlight?.cancel()
        inFlight = nil
        generation &+= 1
        let ticket = generation
        guard !query.isEmpty else {
            return documents.map { SearchHit(id: $0.id) }
        }
        let candidates = candidates(for: query, mode: mode)
        let searchedRevision = revision
        let engine = engineForMode(mode)
        let task = Task { try await engine.search(query, in: candidates) }
        inFlight = task
        let hits = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        // A newer keystroke started while this one ran: its result is stale.
        guard ticket == generation else { throw CancellationError() }
        inFlight = nil
        if searchedRevision == revision {
            last = LastResult(query: query, mode: mode, revision: searchedRevision, hits: hits)
        }
        return hits
    }

    /// The documents to search: the previous hits when the query extends the
    /// previous one in a mode where that is sound, else everything.
    private func candidates(for query: String, mode: SearchMode) -> [SearchDocument] {
        guard let last, last.revision == revision, last.mode == mode, Self.narrows(mode),
              !last.query.isEmpty, query.hasPrefix(last.query)
        else { return documents }
        let ids = Set(last.hits.map(\.id))
        return documents.filter { ids.contains($0.id) }
    }

    /// Exact (substring) and Fuzzy (subsequence) results only shrink as the query
    /// grows; Regex and Mixed results don't.
    static func narrows(_ mode: SearchMode) -> Bool {
        mode == .exact || mode == .fuzzy
    }
}

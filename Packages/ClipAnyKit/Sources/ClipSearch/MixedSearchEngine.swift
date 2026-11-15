import ClipShared

/// Mixed search (F-15 AC5–AC7; ADR-0005): exact, then fuzzy if exact found nothing,
/// then regex if fuzzy found nothing. A later stage runs only when every earlier
/// stage came back empty, and the hits are the first non-empty stage's.
///
/// A long query is safe at every stage: fuzzy falls back to exact past 64 scalars
/// (NFR-07, EC-19), and regex is bounded by its time limit.
public struct MixedSearchEngine: SearchEngine {
    private let stages: [any SearchEngine]

    /// - Parameters: the three stages (tests inject spies).
    public init(
        exact: any SearchEngine = ExactSearchEngine(),
        fuzzy: any SearchEngine = FuzzySearchEngine(),
        regex: any SearchEngine = RegexSearchEngine()
    ) {
        stages = [exact, fuzzy, regex]
    }

    public func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] {
        guard !query.isEmpty else {
            return documents.map { SearchHit(id: $0.id) }
        }
        for stage in stages {
            try Task.checkCancellation()
            let hits = try await stage.search(query, in: documents)
            if !hits.isEmpty {
                return hits
            }
        }
        return []
    }
}

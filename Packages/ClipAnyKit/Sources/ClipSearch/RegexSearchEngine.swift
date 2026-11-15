import ClipShared
import Foundation
import os

/// ICU regular-expression search (F-15 AC3, AC4; ADR-0005).
///
/// - The query is compiled once per call, inside the call, with `.caseInsensitive`
///   and without `.anchorsMatchLines`, so `^\d{3}-\d{4}$` matches "555-1234" but not
///   "call 555-1234" (AC3).
/// - An invalid pattern returns no hits, never an error (AC4): the popup shows its
///   "no results" state.
/// - Matching runs over `text`, then `ocrText`; highlights are the matches in `title`.
/// - One search may spend at most ``timeLimit`` matching. A pathological pattern is
///   stopped there (`BoundedRegex`), and the documents not yet searched are left out
///   (logged), so one keystroke can't hang the popup (NFR-02).
public struct RegexSearchEngine: SearchEngine {
    /// The default budget for one search over all documents.
    public static let defaultTimeLimit: Duration = .milliseconds(250)

    public let timeLimit: Duration

    public init(timeLimit: Duration = RegexSearchEngine.defaultTimeLimit) {
        self.timeLimit = timeLimit
    }

    public func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] {
        try searchNow(query, in: documents)
    }

    func searchNow(_ query: String, in documents: [SearchDocument]) throws -> [SearchHit] {
        guard !query.isEmpty else {
            return documents.map { SearchHit(id: $0.id) }
        }
        guard let regex = try? BoundedRegex(pattern: query, caseInsensitive: true) else { return [] }
        let deadline = ContinuousClock.now + timeLimit
        var hits: [SearchHit] = []
        for (index, document) in documents.enumerated() {
            if index.isMultiple(of: SearchCancellation.stride) {
                try Task.checkCancellation()
            }
            switch Self.firstMatch(regex, in: document, deadline: deadline) {
            case .found:
                hits.append(SearchHit(id: document.id, titleHighlights: regex.matchRanges(in: document.title, deadline: deadline).ranges))
            case .notFound:
                continue
            case .stopped:
                try Task.checkCancellation()
                Log.logger(.search).notice(
                    "regex search ran out of time after \(index, privacy: .public) of \(documents.count, privacy: .public) items"
                )
                return hits
            }
        }
        return hits
    }

    private static func firstMatch(
        _ regex: BoundedRegex,
        in document: SearchDocument,
        deadline: ContinuousClock.Instant
    ) -> BoundedRegex.Search {
        let inText = regex.firstMatch(in: document.text, deadline: deadline)
        guard inText == .notFound, let ocrText = document.ocrText else { return inText }
        return regex.firstMatch(in: ocrText, deadline: deadline)
    }
}

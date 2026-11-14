import ClipShared
import Foundation

/// Case-insensitive literal substring search (F-14, F-15 AC1; ADR-0005).
///
/// A document matches when its title, its searchable text (already capped at
/// 100,000 characters, NFR-06) or its OCR text (F-18) contains the query. Nothing
/// fuzzy: "hlo" does not match "hello world". Highlights are computed for hits only.
public struct ExactSearchEngine: SearchEngine {
    static let options: String.CompareOptions = [.caseInsensitive, .literal]

    public init() {}

    public func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] {
        try Self.search(query, in: documents)
    }

    /// The synchronous core, shared with engines that fall back to Exact.
    static func search(_ query: String, in documents: [SearchDocument]) throws -> [SearchHit] {
        guard !query.isEmpty else {
            return documents.map { SearchHit(id: $0.id) }
        }
        var hits: [SearchHit] = []
        for (index, document) in documents.enumerated() {
            if index.isMultiple(of: SearchCancellation.stride) {
                try Task.checkCancellation()
            }
            if matches(query, document) {
                hits.append(SearchHit(id: document.id, titleHighlights: HighlightRanges.exact(query, in: document.title)))
            }
        }
        return hits
    }

    static func matches(_ query: String, _ document: SearchDocument) -> Bool {
        document.title.range(of: query, options: options) != nil
            || document.text.range(of: query, options: options) != nil
            || document.ocrText?.range(of: query, options: options) != nil
    }
}

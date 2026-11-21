import ClipShared

/// fzf v1-style fuzzy search (F-15 AC2, AC7; ADR-0005).
///
/// A document matches when the query's characters appear in order, case-insensitively,
/// in its title, its searchable text or its OCR text ("hlo" matches "hello world").
///
/// - Per field: a forward scan finds the earliest end of the subsequence, then a
///   backward scan from there finds the tightest start, so the work is O(n) per
///   field with no matrix and no allocation per character (NFR-02, NFR-07).
/// - The window is scored left to right with a greedy assignment: +16 per matched
///   character, +8 when it follows the previous match directly, +8 at a word
///   boundary or camelCase hump, +16 for the haystack's first character, −3 for
///   opening a gap and −1 for each further gap character. A document scores its best
///   field. Hits stay in document order; the popup ranks by score (I-08).
/// - A query longer than ``maxQueryLength`` scalars is searched as an exact
///   substring instead (NFR-07, EC-19).
public struct FuzzySearchEngine: SearchEngine {
    /// Queries longer than this (in Unicode scalars) fall back to `ExactSearchEngine`.
    public static let maxQueryLength = 64

    /// The scoring constants (ADR-0005).
    enum Score {
        static let match = 16
        static let consecutive = 8
        static let boundary = 8
        static let firstCharacter = 16
        static let gapStart = -3
        static let gapExtension = -1
    }

    public init() {}

    public func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] {
        try Self.search(query, in: documents)
    }

    /// The synchronous core, shared with the mixed engine.
    static func search(_ query: String, in documents: [SearchDocument]) throws -> [SearchHit] {
        guard !query.isEmpty else {
            return documents.map { SearchHit(id: $0.id) }
        }
        guard let pattern = FuzzyPattern(query) else {
            return try ExactSearchEngine.search(query, in: documents)
        }
        var hits: [SearchHit] = []
        for (index, document) in documents.enumerated() {
            if index.isMultiple(of: SearchCancellation.stride) {
                try Task.checkCancellation()
            }
            if let hit = pattern.hit(for: document) {
                hits.append(hit)
            }
        }
        return hits
    }
}

/// A query prepared for fuzzy matching: each scalar with the values that match it.
struct FuzzyPattern {
    /// Per query scalar, its lowercase, uppercase and titlecase forms (when each is a
    /// single scalar). A haystack scalar matches if it equals any of them, so the
    /// comparison never allocates.
    private let lower: ContiguousArray<UInt32>
    private let upper: ContiguousArray<UInt32>
    private let title: ContiguousArray<UInt32>
    /// A field can only match if it contains, for each non-ASCII query scalar, one of
    /// exactly the values that match it. Checking that first skips most fields
    /// without the scalar-by-scalar window scan (NFR-02, NFR-07).
    private let anchors: ScalarAnchors?

    var count: Int {
        lower.count
    }

    /// `nil` for an empty query or one longer than `FuzzySearchEngine.maxQueryLength`.
    init?(_ query: String) {
        let scalars = query.unicodeScalars
        // Counting stops early: a 1,000,000-scalar query costs no more than a 65-scalar one.
        guard !scalars.isEmpty, scalars.prefix(FuzzySearchEngine.maxQueryLength + 1).count <= FuzzySearchEngine.maxQueryLength
        else { return nil }
        var lower = ContiguousArray<UInt32>()
        var upper = ContiguousArray<UInt32>()
        var title = ContiguousArray<UInt32>()
        for scalar in scalars {
            let folded = Self.single(scalar.properties.lowercaseMapping) ?? scalar
            lower.append(folded.value)
            upper.append((Self.single(folded.properties.uppercaseMapping) ?? folded).value)
            title.append((Self.single(folded.properties.titlecaseMapping) ?? folded).value)
        }
        self.lower = lower
        self.upper = upper
        self.title = title
        anchors = ScalarAnchors(alternatives: lower.indices.lazy.map { Set([lower[$0], upper[$0], title[$0]]) })
    }

    private static func single(_ mapping: String) -> Unicode.Scalar? {
        let scalars = mapping.unicodeScalars
        guard let first = scalars.first, scalars.index(after: scalars.startIndex) == scalars.endIndex else { return nil }
        return first
    }

    @inline(__always)
    func matches(_ scalar: Unicode.Scalar, at index: Int) -> Bool {
        let value = scalar.value
        return value == lower[index] || value == upper[index] || value == title[index]
    }

    // MARK: Documents

    /// The hit for `document`, or `nil` when no field contains the query in order.
    func hit(for document: SearchDocument) -> SearchHit? {
        if let anchors, !anchors.mayMatch(document) {
            return nil
        }
        let titleMatch = match(in: document.title, highlighting: true)
        var best = titleMatch?.score
        if let score = match(in: document.text, highlighting: false)?.score {
            best = max(best ?? score, score)
        }
        if let ocrText = document.ocrText, let score = match(in: ocrText, highlighting: false)?.score {
            best = max(best ?? score, score)
        }
        guard let best else { return nil }
        return SearchHit(id: document.id, score: best, titleHighlights: titleMatch?.highlights ?? [])
    }

    // MARK: One field

    struct Match: Equatable {
        let score: Int
        /// Matched characters as UTF-16 ranges, adjacent ones merged (only when asked).
        let highlights: [Range<Int>]
    }

    /// The fzf v1 match of the query in `text`, or `nil`.
    func match(in text: String, highlighting: Bool) -> Match? {
        guard let window = window(in: text.unicodeScalars) else { return nil }
        return score(text, window, highlighting: highlighting)
    }

    /// Forward scan to the earliest end of the subsequence, then backward scan from
    /// there to the latest start: the tightest window ending at that end.
    private func window(in view: String.UnicodeScalarView) -> ClosedRange<String.UnicodeScalarView.Index>? {
        var queryIndex = 0
        var index = view.startIndex
        var end: String.UnicodeScalarView.Index?
        while index < view.endIndex {
            if matches(view[index], at: queryIndex) {
                queryIndex += 1
                if queryIndex == count {
                    end = index
                    break
                }
            }
            view.formIndex(after: &index)
        }
        guard let end else { return nil }
        queryIndex = count - 1
        index = end
        while true {
            if matches(view[index], at: queryIndex) {
                if queryIndex == 0 {
                    return index ... end
                }
                queryIndex -= 1
            }
            // The forward scan found every character before `end`, so this can't run
            // off the start; the guard only keeps a logic error from trapping.
            guard index > view.startIndex else { return nil }
            view.formIndex(before: &index)
        }
    }

    /// Scores the window with a greedy left-to-right assignment (ADR-0005).
    private func score(_ text: String, _ window: ClosedRange<String.Index>, highlighting: Bool) -> Match {
        let view = text.unicodeScalars
        var score = 0
        var queryIndex = 0
        var previousMatched = false
        var inGap = false
        var previous: Unicode.Scalar? = window.lowerBound > view.startIndex ? view[view.index(before: window.lowerBound)] : nil
        var highlights: [Range<Int>] = []
        var offset = highlighting ? text.utf16.distance(from: text.startIndex, to: window.lowerBound) : 0
        var index = window.lowerBound
        while true {
            let scalar = view[index]
            let width = UTF16.width(scalar)
            if queryIndex < count, matches(scalar, at: queryIndex) {
                score += FuzzySearchEngine.Score.match
                if previousMatched {
                    score += FuzzySearchEngine.Score.consecutive
                }
                if let previous {
                    if Self.isBoundary(previous, scalar) {
                        score += FuzzySearchEngine.Score.boundary
                    }
                } else {
                    score += FuzzySearchEngine.Score.firstCharacter
                }
                if highlighting {
                    if previousMatched, let last = highlights.last {
                        highlights[highlights.count - 1] = last.lowerBound ..< offset + width
                    } else {
                        highlights.append(offset ..< offset + width)
                    }
                }
                queryIndex += 1
                previousMatched = true
                inGap = false
            } else {
                score += inGap ? FuzzySearchEngine.Score.gapExtension : FuzzySearchEngine.Score.gapStart
                inGap = true
                previousMatched = false
            }
            guard index < window.upperBound else { break }
            offset += width
            previous = scalar
            view.formIndex(after: &index)
        }
        return Match(score: score, highlights: highlights)
    }

    /// A word boundary (a letter or digit after anything else) or a camelCase hump
    /// (an uppercase letter after a lowercase one).
    static func isBoundary(_ previous: Unicode.Scalar, _ current: Unicode.Scalar) -> Bool {
        guard isAlphanumeric(current) else { return false }
        if !isAlphanumeric(previous) {
            return true
        }
        return isLowercase(previous) && isUppercase(current)
    }

    private static func isAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.isASCII {
            let value = scalar.value
            return (0x30 ... 0x39).contains(value) || (0x41 ... 0x5A).contains(value) || (0x61 ... 0x7A).contains(value)
        }
        return scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }

    private static func isLowercase(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII ? (0x61 ... 0x7A).contains(scalar.value) : scalar.properties.isLowercase
    }

    private static func isUppercase(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII ? (0x41 ... 0x5A).contains(scalar.value) : scalar.properties.isUppercase
    }
}

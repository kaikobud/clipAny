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
        let prepared = ExactQuery(query)
        var hits: [SearchHit] = []
        for (index, document) in documents.enumerated() {
            if index.isMultiple(of: SearchCancellation.stride) {
                try Task.checkCancellation()
            }
            if prepared.matches(document) {
                hits.append(SearchHit(id: document.id, titleHighlights: HighlightRanges.exact(query, in: document.title)))
            }
        }
        return hits
    }

    static func matches(_ query: String, _ document: SearchDocument) -> Bool {
        ExactQuery(query).matches(document)
    }
}

/// A query prepared for Foundation's case-insensitive literal search, with fast
/// paths that decide most documents without it (NFR-02, NFR-07). Foundation stays
/// the definition of a match (ADR-0005); a fast path only answers where its answer
/// is certain:
///
/// - **ASCII query:** a byte scan decides every hit, and every miss in ASCII text.
///   Only a miss in text with non-ASCII characters asks Foundation, whose case
///   folding can match ASCII letters there ("ß" ~ "ss", "ﬁ" ~ "fi", Kelvin "K" ~ "k").
/// - **Non-ASCII query:** a text that lacks every scalar case-related to one of the
///   query's non-ASCII scalars can't match (`ScalarAnchors`); only the others ask
///   Foundation. A query whose non-ASCII scalars are all related to ASCII letters
///   (such as Kelvin "K", "ſ" or "ﬀ") always asks Foundation: its folding is not
///   modelled here (Foundation finds "ﬀ" in "file").
struct ExactQuery {
    let query: String
    private let ascii: ASCIIQuery?
    private let anchors: ScalarAnchors?

    init(_ query: String) {
        self.query = query
        ascii = ASCIIQuery(query)
        anchors = ascii == nil ? ScalarAnchors(query) : nil
    }

    func matches(_ document: SearchDocument) -> Bool {
        contains(document.title) || contains(document.text) || document.ocrText.map(contains) == true
    }

    /// Whether `text` contains the query, case-insensitively.
    func contains(_ text: String) -> Bool {
        if let ascii {
            switch ascii.find(in: text) {
            case .found: return true
            case .notFound: return false
            case .undecided: break
            }
        } else if let anchors, !anchors.mayMatch(text) {
            return false
        }
        return text.range(of: query, options: ExactSearchEngine.options) != nil
    }
}

/// An ASCII query, lowercased, for a case-insensitive byte scan of UTF-8 text.
struct ASCIIQuery {
    /// The answer of a byte scan.
    enum Scan: Equatable {
        case found
        /// Certain: the text is all ASCII.
        case notFound
        /// The text has non-ASCII characters (or no contiguous UTF-8 storage).
        case undecided
    }

    private let bytes: [UInt8]

    /// `nil` for an empty query or one with any non-ASCII character.
    init?(_ query: String) {
        guard !query.isEmpty, query.utf8.allSatisfy({ $0 < 0x80 }) else { return nil }
        bytes = query.utf8.map(Self.lowercase)
    }

    /// ASCII A–Z to a–z; every other byte unchanged.
    static func lowercase(_ byte: UInt8) -> UInt8 {
        byte &- 65 < 26 ? byte | 0x20 : byte
    }

    /// Whether `text` contains the query, ASCII letters compared case-insensitively.
    func find(in text: String) -> Scan {
        text.utf8.withContiguousStorageIfAvailable { scan($0) } ?? .undecided
    }

    private func scan(_ haystack: UnsafeBufferPointer<UInt8>) -> Scan {
        let count = haystack.count
        let length = bytes.count
        let lastStart = count - length
        let first = bytes[0]
        var sawNonASCII = false
        var index = 0
        while index < count {
            let byte = haystack[index]
            if byte >= 0x80 {
                // UTF-8 continuation and lead bytes never equal an ASCII query byte.
                sawNonASCII = true
            } else if index <= lastStart, Self.lowercase(byte) == first {
                var offset = 1
                while offset < length, Self.lowercase(haystack[index + offset]) == bytes[offset] {
                    offset += 1
                }
                if offset == length {
                    return .found
                }
            }
            index += 1
        }
        return sawNonASCII ? .undecided : .notFound
    }
}

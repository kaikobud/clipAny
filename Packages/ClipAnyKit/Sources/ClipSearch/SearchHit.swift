import ClipShared

/// One search result (ADR-0005).
public struct SearchHit: Sendable, Equatable {
    public let id: ItemID
    /// Engines that rank (Fuzzy) set this; Exact and Regex leave it 0.
    public let score: Int
    /// Matches inside the document's `title`, as UTF-16 offsets, so the row can
    /// highlight them (F-16). Matches beyond the title are not listed.
    public let titleHighlights: [Range<Int>]

    public init(id: ItemID, score: Int = 0, titleHighlights: [Range<Int>] = []) {
        self.id = id
        self.score = score
        self.titleHighlights = titleHighlights
    }
}

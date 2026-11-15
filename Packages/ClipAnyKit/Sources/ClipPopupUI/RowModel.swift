import ClipSearch
import ClipShared

/// One row of the popup list (architecture §3.9). Built from a `ClipSummary`; no
/// representation bytes (NFR-04).
public struct RowModel: Sendable, Equatable, Identifiable {
    public let summary: ClipSummary
    /// UTF-16 ranges of the query's matches in ``title`` (F-16).
    public let titleHighlights: [Range<Int>]
    /// 1-based position in the list, pins included.
    public let position: Int
    /// The first row of the second group: the view draws a separator above it (F-27).
    public let startsGroup: Bool

    public init(summary: ClipSummary, titleHighlights: [Range<Int>] = [], position: Int, startsGroup: Bool = false) {
        self.summary = summary
        self.titleHighlights = titleHighlights
        self.position = position
        self.startsGroup = startsGroup
    }

    public var id: ItemID {
        summary.id
    }

    /// The custom title if set (F-29), else the captured one.
    public var title: String {
        summary.displayTitle
    }

    public var isPinned: Bool {
        summary.isPinned
    }

    public var pinKey: PinKey? {
        summary.pinKey
    }

    /// The ⌘-number hint for rows 1–9 (F-20 AC4).
    public var quickSelectNumber: Int? {
        position <= 9 ? position : nil
    }

    /// The list rows: pins and unpinned items as two groups in `placement` order
    /// (F-27, architecture §4.5). With search hits, only hits are kept, in the
    /// summaries' order within each group, or by descending score when
    /// `rankByScore` (Fuzzy, I-08).
    public static func rows(
        from summaries: [ClipSummary],
        hits: [ItemID: SearchHit]?,
        placement: PinPlacement,
        rankByScore: Bool = false
    ) -> [RowModel] {
        let kept = hits.map { hits in summaries.filter { hits[$0.id] != nil } } ?? summaries
        var pins = kept.filter(\.isPinned).sorted { ($0.pinOrder ?? .max) < ($1.pinOrder ?? .max) }
        var unpinned = kept.filter { !$0.isPinned }
        if rankByScore, let hits {
            pins = ranked(pins, hits)
            unpinned = ranked(unpinned, hits)
        }
        let groups = placement == .top ? [pins, unpinned] : [unpinned, pins]
        var rows: [RowModel] = []
        for (groupIndex, group) in groups.enumerated() {
            for (index, summary) in group.enumerated() {
                rows.append(RowModel(
                    summary: summary,
                    titleHighlights: hits?[summary.id]?.titleHighlights ?? [],
                    position: rows.count + 1,
                    startsGroup: groupIndex == 1 && index == 0 && !rows.isEmpty
                ))
            }
        }
        return rows
    }

    /// Stable sort by descending score.
    private static func ranked(_ summaries: [ClipSummary], _ hits: [ItemID: SearchHit]) -> [ClipSummary] {
        summaries.enumerated()
            .sorted { lhs, rhs in
                let left = hits[lhs.element.id]?.score ?? 0
                let right = hits[rhs.element.id]?.score ?? 0
                return left != right ? left > right : lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}

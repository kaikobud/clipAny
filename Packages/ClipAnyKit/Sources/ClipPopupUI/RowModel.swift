import ClipSearch
import ClipShared
import CoreGraphics
import Foundation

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

    /// The custom title if set (F-29), else the captured one; its first line only
    /// (F-50 AC2: a row is one line; the captured title is already its first line).
    public var title: String {
        let title = summary.displayTitle
        guard let newline = title.firstIndex(where: \.isNewline) else { return title }
        return String(title[..<newline])
    }

    /// There are lines the row doesn't show (F-50 AC2): of the custom title if there is
    /// one, else of the captured text, whose title is only its first line.
    public var hasMoreLines: Bool {
        summary.displayTitle.contains(where: \.isNewline) || (summary.customTitle == nil && summary.hasMoreLines)
    }

    /// The text the row draws: ``title``, or with "Show special symbols" on (F-52)
    /// its tabs and edge spaces as symbols plus a newline symbol when it goes on
    /// (F-50 AC2). Applied at render time only; ``titleHighlights`` still fit the
    /// mapped text, which has the same UTF-16 length up to the appended symbol.
    public func displayTitle(showSpecialSymbols: Bool) -> String {
        guard showSpecialSymbols else { return title }
        let mapped = SpecialSymbols.map(title)
        return hasMoreLines ? mapped + String(SpecialSymbols.newline) : mapped
    }

    /// The colour a swatch shows next to the title, from the item's `colorHex`: for hex
    /// text only with "Show HEX colour swatch" on (F-06 AC1, AC2), for a native colour
    /// item always (AC3). `nil` without a colour.
    public func swatchColor(showHexSwatch: Bool) -> HexColor? {
        guard showHexSwatch || summary.kind == .color, let hex = summary.colorHex else { return nil }
        return HexColor(hex)
    }

    /// VoiceOver: the swatch's colour, e.g. "Colour #FF8800" (F-06, F-57).
    public static func swatchAccessibilityLabel(_ color: HexColor) -> String {
        String(
            localized: "Colour \(color.hexString)",
            comment: "VoiceOver: a colour swatch in a row. The argument is a HEX code like #FF8800 (F-06)."
        )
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

    // MARK: Display (T-033)

    /// "⌘1"…"⌘9" for the first nine rows (F-20 AC4), else `nil`.
    public var shortcutHint: String? {
        quickSelectNumber.map { "⌘\($0)" }
    }

    /// Pinned rows show a pin glyph (F-26 AC1).
    public var showsPinIndicator: Bool {
        isPinned
    }

    /// Protected rows show a lock (F-67).
    public var showsProtectIndicator: Bool {
        summary.isProtected
    }

    /// "⌘K" for a pin with key K (F-28); `nil` for unpinned rows and pins without a key.
    public var pinKeyHint: String? {
        guard isPinned, let pinKey else { return nil }
        return "⌘" + pinKey.rawValue.uppercased()
    }

    /// The PNG thumbnail an image row shows instead of its title (F-04 AC1).
    public var thumbnailPNG: Data? {
        summary.kind == .image ? summary.thumbnailPNG : nil
    }

    /// The thumbnail's display size: the image scaled down (never up) so that it
    /// fits an image row of the "Image height" setting, aspect ratio kept (F-04 AC1,
    /// F-51 AC1). `nil` for rows without a thumbnail.
    public func thumbnailSize(imageHeight: Int) -> CGSize? {
        guard thumbnailPNG != nil else { return nil }
        let maxHeight = PopupLayout.thumbnailMaxHeight(imageHeight: imageHeight)
        guard let pixels = summary.pixelSize, pixels.width > 0, pixels.height > 0 else {
            return CGSize(width: maxHeight, height: maxHeight)
        }
        let width = CGFloat(pixels.width)
        let height = CGFloat(pixels.height)
        let scale = min(1, maxHeight / height)
        return CGSize(width: (width * scale).rounded(), height: (height * scale).rounded())
    }

    /// The row's height: a text row, or an image row of at most `imageHeight`
    /// points (F-51 AC1).
    public func rowHeight(imageHeight: Int) -> CGFloat {
        thumbnailPNG == nil ? PopupLayout.rowHeight : PopupLayout.imageRowHeight(imageHeight: imageHeight)
    }

    /// The app the item was copied from (F-32 AC1), e.g. "Safari"; `nil` if unknown.
    public var sourceName: String? {
        summary.source?.name
    }

    /// The bundle identifier whose icon the row shows (F-32 AC2): only with "Show app
    /// icons" on (off by default) and a known source app.
    public func appIconBundleID(showAppIcons: Bool) -> String? {
        guard showAppIcons, let bundleID = summary.source?.bundleID, !bundleID.isEmpty else { return nil }
        return bundleID
    }

    /// The item's kind, spoken by VoiceOver (F-57).
    public var kindDescription: String {
        switch summary.kind {
        case .text: String(localized: "Text", comment: "VoiceOver: the kind of a history item.")
        case .richText: String(localized: "Rich text", comment: "VoiceOver: the kind of a history item.")
        case .image: String(localized: "Image", comment: "VoiceOver: the kind of a history item, and the image in the preview (F-31).")
        case .file: String(localized: "File", comment: "VoiceOver: the kind of a history item.")
        case .color: String(
                localized: "Colour",
                comment: "Colour: the kind of a history item (VoiceOver) and a highlight style, a yellow background (F-16)."
            )
        }
    }

    /// The badge of a file item whose files were moved or deleted (EC-03), also read by
    /// VoiceOver; `nil` for other kinds, unchecked items and files that are there.
    public func missingBadge(_ files: MissingFiles?) -> String? {
        summary.kind == .file ? files?.badge : nil
    }

    /// VoiceOver: the title, the kind, whether the item is pinned (F-57 AC1) and whether it
    /// is protected (F-67), e.g. "Invoice 2024, Text, Unpinned".
    public var accessibilityLabel: String {
        let pinState = isPinned
            ? String(localized: "Pinned", comment: "VoiceOver: the item is pinned.")
            : String(localized: "Unpinned", comment: "VoiceOver: the item isn't pinned (F-57).")
        let protection = showsProtectIndicator
            ? String(localized: "Protected", comment: "VoiceOver: the item is protected from eviction and Clear (F-67).")
            : nil
        return [title, kindDescription, pinState, protection].compactMap(\.self).joined(separator: ", ")
    }

    /// VoiceOver: the quick-select shortcut of rows 1–9.
    public var accessibilityHint: String? {
        quickSelectNumber.map { number in
            String(localized: "Command-\(number) selects this item.", comment: "VoiceOver hint. The argument is a digit 1-9.")
        }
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

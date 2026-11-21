import CoreGraphics

/// The popup list's structure and sizes, independent of SwiftUI (F-27, F-49, F-50).
public enum PopupLayout {
    /// The height of a text row.
    public static let rowHeight: CGFloat = 26
    public static let headerHeight: CGFloat = 30
    public static let searchFieldHeight: CGFloat = 38
    public static let footerHeight: CGFloat = 34
    /// The list's padding above the first row and below the last.
    public static let listVerticalPadding: CGFloat = 4
    /// A divider line: below the search field, and above the footer when shown.
    public static let dividerHeight: CGFloat = 1
    /// The default width of a popup the user never resized (F-49).
    public static let defaultWidth: CGFloat = 450
    public static let minimumWidth: CGFloat = 300

    /// The rows in order, with a separator above the first row of the second group
    /// (pins on top: below the pins; pins at the bottom: above them), F-27.
    public static func entries(for rows: [RowModel]) -> [PopupListEntry] {
        var entries: [PopupListEntry] = []
        entries.reserveCapacity(rows.count + 1)
        for row in rows {
            if row.startsGroup {
                entries.append(PopupListEntry(kind: .separator, row: nil, id: "separator"))
            }
            entries.append(PopupListEntry(kind: .row, row: row, id: "row-\(row.id.rawValue)"))
        }
        return entries
    }

    /// Everything but the rows: header, search field, the dividers, the list's
    /// padding and the footer, so that N rows fit exactly (F-50 AC3).
    public static func chromeHeight(showHeader: Bool, showSearchField: Bool, showFooter: Bool) -> CGFloat {
        (showHeader ? headerHeight : 0) + (showSearchField ? searchFieldHeight : 0) + dividerHeight
            + 2 * listVerticalPadding + (showFooter ? footerHeight + dividerHeight : 0)
    }

    /// The smallest popup height: room for three rows (F-49 AC2).
    public static func minimumHeight(showHeader: Bool, showSearchField: Bool, showFooter: Bool) -> CGFloat {
        height(forVisibleRows: 3, showHeader: showHeader, showSearchField: showSearchField, showFooter: showFooter)
    }

    /// The popup height that shows exactly `rows` text rows (F-50 AC3).
    public static func height(forVisibleRows rows: Int, showHeader: Bool, showSearchField: Bool, showFooter: Bool) -> CGFloat {
        chromeHeight(showHeader: showHeader, showSearchField: showSearchField, showFooter: showFooter) + CGFloat(rows) * rowHeight
    }

    /// The space above and below a thumbnail inside its row.
    public static let thumbnailVerticalPadding: CGFloat = 2

    /// An image row is "Image height" points tall, never below a text row (F-51 AC1:
    /// with 40, image rows are at most 40 pt).
    public static func imageRowHeight(imageHeight: Int) -> CGFloat {
        max(rowHeight, CGFloat(max(imageHeight, 1)))
    }

    /// The tallest thumbnail an image row shows: the setting, less the padding
    /// where the row is no taller than the setting.
    public static func thumbnailMaxHeight(imageHeight: Int) -> CGFloat {
        let height = CGFloat(max(imageHeight, 1))
        return max(1, min(height, imageRowHeight(imageHeight: imageHeight) - 2 * thumbnailVerticalPadding))
    }
}

/// One entry of the popup list: a row, or the separator between the two groups.
public struct PopupListEntry: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case row, separator
    }

    public let kind: Kind
    public let row: RowModel?
    public let id: String
}

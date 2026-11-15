import ClipShared
import Foundation
import Testing
@testable import ClipPopupUI

/// The list's entries: rows plus the separator between the pin group and the rest (F-27).
struct PopupLayoutTests {
    private static func summary(_ id: Int64, pinOrder: Int? = nil) -> ClipSummary {
        let date = Date(timeIntervalSince1970: 1_800_000_000 - Double(id))
        return ClipSummary(
            id: ItemID(id), kind: .text, title: "item \(id)", isPinned: pinOrder != nil, pinOrder: pinOrder,
            firstCopiedAt: date, lastCopiedAt: date, byteSize: 6
        )
    }

    private static let history = [summary(1), summary(2), summary(3, pinOrder: 1), summary(4), summary(5, pinOrder: 0)]

    @Test func testPinsTopThenSeparator() {
        let rows = RowModel.rows(from: Self.history, hits: nil, placement: .top)
        let entries = PopupLayout.entries(for: rows)
        #expect(entries.map(\.kind) == [.row, .row, .separator, .row, .row, .row])
        #expect(entries.compactMap(\.row).map(\.id.rawValue) == [5, 3, 1, 2, 4])
        #expect(entries.compactMap(\.row).map(\.isPinned) == [true, true, false, false, false])
        #expect(entries.compactMap(\.row).map(\.position) == [1, 2, 3, 4, 5])
    }

    @Test func testPinsBottomAfterSeparator() {
        let rows = RowModel.rows(from: Self.history, hits: nil, placement: .bottom)
        let entries = PopupLayout.entries(for: rows)
        #expect(entries.map(\.kind) == [.row, .row, .row, .separator, .row, .row])
        #expect(entries.compactMap(\.row).map(\.isPinned) == [false, false, false, true, true])
    }

    @Test func testNoSeparatorWithOneGroup() {
        let rows = RowModel.rows(from: [Self.summary(1), Self.summary(2)], hits: nil, placement: .top)
        #expect(PopupLayout.entries(for: rows).map(\.kind) == [.row, .row])
    }

    @Test func testMinimumHeightFitsThreeRows() {
        let chrome = PopupLayout.chromeHeight(showHeader: true, showSearchField: true, showFooter: true)
        let minimum = PopupLayout.minimumHeight(showHeader: true, showSearchField: true, showFooter: true)
        #expect(minimum == chrome + 3 * PopupLayout.rowHeight)
        #expect(PopupLayout.chromeHeight(showHeader: false, showSearchField: true, showFooter: false) < chrome)
    }

    @Test func testContentHeightForMaxVisibleRows() {
        let chrome = PopupLayout.chromeHeight(showHeader: true, showSearchField: true, showFooter: true)
        let height = PopupLayout.height(forVisibleRows: 5, showHeader: true, showSearchField: true, showFooter: true)
        #expect(height == chrome + 5 * PopupLayout.rowHeight)
    }
}

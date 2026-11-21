import ClipSettings
import CoreGraphics
import Foundation
import Testing
@testable import ClipPopupUI

/// The popup's size (F-49, F-50 AC3/AC4), independent of AppKit; the app-hosted
/// `PopupControllerTests.testResizeSavedAndMinimumEnforced` checks the real panel.
@MainActor
struct PopupSizeTests {
    private let chrome = PopupSizing.Chrome(showHeader: true, showSearchField: true, showFooter: true)
    private var chromeHeight: CGFloat {
        PopupLayout.chromeHeight(showHeader: true, showSearchField: true, showFooter: true)
    }

    /// F-49 AC1: the size the popup was resized to (600 × 400) is saved with the
    /// settings and is the size it opens at next time, also after a relaunch (a new
    /// settings store over the same preferences).
    @Test func testResizedFrameRestored() throws {
        let suite = "test-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let settings = try SettingsStore(defaults: #require(UserDefaults(suiteName: suite)))
        #expect(PopupSizing.openingSize(saved: settings.popupFrame?.size, maxVisibleRows: 0, chrome: chrome) == CGSize(
            width: 450,
            height: 500
        ))

        settings.popupFrame = CGRect(x: 100, y: 200, width: 600, height: 400)

        let relaunched = try SettingsStore(defaults: #require(UserDefaults(suiteName: suite)))
        let size = PopupSizing.openingSize(saved: relaunched.popupFrame?.size, maxVisibleRows: relaunched.maxVisibleRows, chrome: chrome)
        #expect(size == CGSize(width: 600, height: 400))
    }

    /// F-49 AC2: it can't be smaller than three rows tall (with whatever chrome is
    /// shown), nor narrower than the minimum width; a smaller saved size opens at the
    /// minimum.
    @Test func testMinimumHeightThreeRows() {
        let minimum = PopupSizing.minimumSize(chrome: chrome)
        #expect(minimum.height == chromeHeight + 3 * PopupLayout.rowHeight)
        #expect(minimum.width == PopupLayout.minimumWidth)
        let bare = PopupSizing.minimumSize(chrome: .init(showHeader: false, showSearchField: false, showFooter: false))
        #expect(bare.height == PopupLayout.chromeHeight(showHeader: false, showSearchField: false, showFooter: false) + 3 * PopupLayout
            .rowHeight)

        let opened = PopupSizing.openingSize(saved: CGSize(width: 100, height: 40), maxVisibleRows: 0, chrome: chrome)
        #expect(opened == minimum)
    }

    /// F-50 AC3: "Maximum visible rows" = 5 makes the list exactly five rows tall,
    /// whatever the saved height, keeping the saved width; 20 items then scroll.
    @Test func testMaxVisibleRowsFive() {
        let size = PopupSizing.openingSize(saved: CGSize(width: 520, height: 700), maxVisibleRows: 5, chrome: chrome)
        #expect(size == CGSize(width: 520, height: chromeHeight + 5 * PopupLayout.rowHeight))
        #expect((size.height - chromeHeight) / PopupLayout.rowHeight == 5)
        // Without a search field shown on open ("During search"), still five rows.
        let duringSearch = PopupSizing.Chrome(showHeader: true, showSearchField: false, showFooter: true)
        let compact = PopupSizing.openingSize(saved: nil, maxVisibleRows: 5, chrome: duringSearch)
        #expect(compact.height == PopupLayout.chromeHeight(showHeader: true, showSearchField: false, showFooter: true) + 5 * PopupLayout
            .rowHeight)
    }

    /// F-50 AC4: "Maximum visible rows" = 0 (unlimited, the default) uses the saved
    /// size, whatever the item count; the setting is 0 or 3…100.
    @Test func testMaxVisibleRowsZeroUsesSavedSize() throws {
        #expect(SettingsDefaults.maxVisibleRows == 0)
        #expect(PopupSizing.openingSize(saved: CGSize(width: 600, height: 400), maxVisibleRows: 0, chrome: chrome) == CGSize(
            width: 600,
            height: 400
        ))
        #expect(PopupSizing.openingSize(saved: nil, maxVisibleRows: 0, chrome: chrome) == SettingsDefaults.popupSize)

        let suite = "test-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let settings = try SettingsStore(defaults: #require(UserDefaults(suiteName: suite)))
        settings.maxVisibleRows = 2
        #expect(settings.maxVisibleRows == 3)
        settings.maxVisibleRows = -4
        #expect(settings.maxVisibleRows == 0)
        settings.maxVisibleRows = 500
        #expect(settings.maxVisibleRows == 100)
    }
}

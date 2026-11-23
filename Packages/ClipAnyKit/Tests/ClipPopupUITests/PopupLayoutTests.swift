import AppKit
import Carbon.HIToolbox
import ClipHotkeys
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import SwiftUI
import Testing
@testable import ClipPopupUI

/// The list's entries: rows plus the separator between the pin group and the rest (F-27).
@Suite(.timeLimit(.minutes(1)))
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

    /// F-56: in the narrowest popup a footer label that doesn't fit is cut, never wrapped
    /// (even the English ones don't all fit).
    @Test @MainActor func testFooterLabelsNeverWrapAtMinimumWidth() {
        let footer = NSHostingController(rootView: FooterView(productName: "clipAny", perform: { _ in }).controls)
        let roomy = footer.sizeThatFits(in: CGSize(width: 1000, height: 1000))
        let narrow = footer.sizeThatFits(in: CGSize(width: PopupLayout.minimumWidth, height: 1000))
        #expect(roomy.width > PopupLayout.minimumWidth, "the labels need more than the minimum width")
        #expect(narrow.height == roomy.height)
        #expect(narrow.width <= PopupLayout.minimumWidth)
    }

    /// F-27: changing "Pinned items" in Settings regroups an open popup at once, with
    /// the separator moving along and the selection staying on the same item.
    @Test @MainActor func testPlacementChangeAppliesLive() async {
        let harness = await Harness([FakeHistory.text(5, "pin a", pinOrder: 0), FakeHistory.text(6, "pin b", pinOrder: 1)] + items(
            "one",
            "two"
        ))
        #expect(harness.titles == ["pin a", "pin b", "one", "two"])
        await harness.send(.moveDown, .moveDown) // "one"

        harness.settings.pinPlacement = .bottom
        await harness.waitUntil { harness.titles == ["one", "two", "pin a", "pin b"] }

        #expect(PopupLayout.entries(for: harness.viewModel.rows).map(\.kind) == [.row, .row, .separator, .row, .row])
        #expect(harness.selectedTitle == "one")
        #expect(harness.viewModel.rows.map(\.quickSelectNumber) == [1, 2, 3, 4])

        harness.settings.pinPlacement = .top
        await harness.waitUntil { harness.titles == ["pin a", "pin b", "one", "two"] }
        #expect(PopupLayout.entries(for: harness.viewModel.rows).map(\.kind) == [.row, .row, .separator, .row, .row])
        #expect(harness.selectedTitle == "one")

        // A shown search follows too, keeping the grouping (I-08): "n" matches both pins and "one".
        await harness.type("n")
        #expect(harness.titles == ["pin a", "pin b", "one"])
        harness.settings.pinPlacement = .bottom
        await harness.waitUntil { harness.titles == ["one", "pin a", "pin b"] }
        #expect(harness.viewModel.rows.map(\.startsGroup) == [false, true, false])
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

    /// F-53 AC1: with the footer hidden, the popup draws no footer (its height drops
    /// by the footer and its divider), and ⌥⌘⌫, ⇧⌥⌘⌫ and ⌘, still reach their
    /// actions through the popup's key routing.
    @Test @MainActor func testFooterHiddenShortcutsStillWork() async {
        let shown = await HostedPopup(items("one", "two"))
        let hidden = await HostedPopup(items("one", "two")) { $0.showFooter = false }
        #expect(shown.chrome.showsFooter)
        #expect(!hidden.chrome.showsFooter)
        #expect(hidden.chrome.showsHeader && hidden.chrome.showsSearchField)
        #expect(shown.fittingHeight - hidden.fittingHeight == PopupLayout.footerHeight + PopupLayout.dividerHeight)

        #expect(await hidden.press(kVK_Delete, "\u{7F}", [.command, .option]))
        #expect(hidden.harness.actions.clearRequests == [.unpinned])
        #expect(await hidden.press(kVK_Delete, "\u{7F}", [.command, .option, .shift]))
        #expect(hidden.harness.actions.clearRequests == [.unpinned, .all])
        #expect(await hidden.press(kVK_ANSI_Comma, ",", .command))
        #expect(hidden.harness.actions.settingsCount == 1)
        // The list keys still work too.
        #expect(await hidden.press(kVK_DownArrow, "\u{F701}"))
        #expect(hidden.harness.selectedTitle == "two")
    }

    /// F-53 AC2: with "Show title (header)" off and "Show search field" = Always, the
    /// popup draws no title, the search field is there (with its height) and holds
    /// key focus, and typing "a" filters the list.
    @Test @MainActor func testHeaderHiddenSearchFieldStillFocused() async throws {
        let shown = await HostedPopup(items("apple", "berry", "cherry"))
        let popup = await HostedPopup(items("apple", "berry", "cherry")) { settings in
            settings.showHeader = false
            settings.searchFieldVisibility = .always
        }
        #expect(!popup.chrome.showsHeader)
        #expect(popup.chrome.showsSearchField && popup.chrome.showsFooter)
        #expect(shown.fittingHeight - popup.fittingHeight == PopupLayout.headerHeight)

        let field = try #require(popup.searchFields.first)
        #expect(popup.searchFields.count == 1)
        #expect(field.frame.height > 0, "revealed, not collapsed")
        popup.searchField.focus()
        let editor = try #require(popup.searchField.editor)
        #expect(popup.window.firstResponder === editor)
        #expect(editor.delegate === field, "the search field's own field editor")

        editor.insertText("a", replacementRange: editor.selectedRange())
        await popup.harness.viewModel.pendingSearch?.value
        #expect(popup.harness.viewModel.query == "a")
        #expect(popup.harness.titles == ["apple"])
    }

    @Test func testContentHeightForMaxVisibleRows() {
        let chrome = PopupLayout.chromeHeight(showHeader: true, showSearchField: true, showFooter: true)
        let height = PopupLayout.height(forVisibleRows: 5, showHeader: true, showSearchField: true, showFooter: true)
        #expect(height == chrome + 5 * PopupLayout.rowHeight)
    }
}

/// `PopupRootView` over a `Harness`, hosted in an off-screen window (never shown),
/// with the popup's key routing, as `PopupController` wires them.
@MainActor
private final class HostedPopup {
    let harness: Harness
    let searchField = SearchFieldController()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 450, height: 500), styleMask: [.titled], backing: .buffered, defer: true)
    let host: NSHostingView<PopupRootView>
    let keys: PopupKeyHandler

    init(_ summaries: [ClipSummary], configure: (SettingsStore) -> Void = { _ in }) async {
        harness = await Harness(summaries)
        configure(harness.settings)
        host = NSHostingView(rootView: PopupRootView(
            viewModel: harness.viewModel,
            settings: harness.settings,
            searchField: searchField,
            thumbnails: ThumbnailCache(),
            appIcons: AppIconCache { _ in nil },
            productName: "clipAny",
            contrast: DisplayContrast()
        ))
        keys = PopupKeyHandler(
            viewModel: harness.viewModel,
            searchField: searchField,
            bindings: { pinKeys in
                var bindings = LocalBindings.defaults
                bindings.pinKeys = pinKeys
                return bindings
            },
            pasteboardText: { nil }
        )
        window.contentView = host
        host.layoutSubtreeIfNeeded()
    }

    /// What the root view shows around the list, from the same settings.
    var chrome: PopupChrome {
        PopupChrome(settings: harness.settings, showsSearchField: harness.viewModel.showsSearchField)
    }

    /// The content's smallest height: the header, field, footer and three rows.
    var fittingHeight: CGFloat {
        host.fittingSize.height
    }

    var searchFields: [NSSearchField] {
        func fields(in view: NSView) -> [NSSearchField] {
            (view as? NSSearchField).map { [$0] } ?? view.subviews.flatMap(fields(in:))
        }
        return fields(in: host)
    }

    /// A key-down through the popup's routing; `true` when it was a popup command.
    func press(_ keyCode: Int, _ characters: String, _ modifiers: KeyModifiers = []) async -> Bool {
        let handled = keys.handle(KeyPress(keyCode: UInt16(keyCode), charactersIgnoringModifiers: characters, modifiers: modifiers))
        for _ in 0 ..< 20 {
            await Task.yield()
        }
        return handled
    }
}

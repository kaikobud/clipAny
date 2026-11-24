import AppKit
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPopupUI

/// VoiceOver labels of the popup (F-57, NFR-14).
@MainActor
struct AccessibilityLabelTests {
    private static func row(_ kind: ItemKind, title: String, pinned: Bool, protected: Bool = false, position: Int = 1) -> RowModel {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        return RowModel(
            summary: ClipSummary(
                id: ItemID(1), kind: kind, title: title, customTitle: nil, isPinned: pinned, pinKey: nil, pinOrder: pinned ? 0 : nil,
                firstCopiedAt: date, lastCopiedAt: date, source: nil, thumbnailPNG: nil, pixelSize: nil, byteSize: 10,
                isProtected: protected
            ),
            position: position
        )
    }

    /// F-57 AC1: moving down announces the title, the type and whether it is pinned.
    @Test func testRowLabelIncludesTitleTypeAndPinned() {
        #expect(Self.row(.text, title: "Invoice 2024", pinned: true).accessibilityLabel == "Invoice 2024, Text, Pinned")
        #expect(Self.row(.text, title: "Invoice 2024", pinned: false).accessibilityLabel == "Invoice 2024, Text, Unpinned")
        #expect(Self.row(.image, title: "Image 1200×800", pinned: false).accessibilityLabel == "Image 1200×800, Image, Unpinned")
        #expect(Self.row(.file, title: "a.pdf +2", pinned: true).accessibilityLabel == "a.pdf +2, File, Pinned")
        #expect(Self.row(.richText, title: "bold", pinned: false).accessibilityLabel == "bold, Rich text, Unpinned")
        #expect(Self.row(.color, title: "#FF8800", pinned: false).accessibilityLabel == "#FF8800, Colour, Unpinned")
        // F-67.
        #expect(Self.row(.text, title: "x", pinned: false, protected: true).accessibilityLabel == "x, Text, Unpinned, Protected")
        // The quick-select shortcut is a hint, not part of the label.
        #expect(Self.row(.text, title: "x", pinned: false, position: 3).accessibilityHint?.contains("3") == true)
    }

    /// F-57 AC1: the search field has a VoiceOver label, and opening the popup tells
    /// VoiceOver that it has the focus, so it is announced.
    @Test func testSearchFieldLabelled() async {
        let harness = await Harness([FakeHistory.text(1, "a")])
        let field = NSSearchField()
        let controller = SearchFieldController()
        let coordinator = SearchFieldCoordinator(viewModel: harness.viewModel, controller: controller)
        var posted: [(NSSearchField, NSAccessibility.Notification)] = []
        controller.postNotification = { posted.append(($0, $1)) }

        controller.announceFocus()
        #expect(posted.isEmpty, "no field yet")

        coordinator.configure(field)
        #expect(field.accessibilityLabel() == "Search clipboard history")
        #expect(field.placeholderString == "Type to search")

        controller.announceFocus()
        #expect(posted.count == 1)
        #expect(posted.first?.0 === field)
        #expect(posted.first?.1 == .focusedUIElementChanged)
    }
}

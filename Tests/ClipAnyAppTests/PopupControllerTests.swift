import AppKit
import ClipPopupUI
import ClipSettings
import ClipShared
import Testing
@testable import ClipAnyApp

/// The popup controller inside the composed app (a real panel and window server).
@MainActor
@Suite(.serialized)
struct PopupControllerTests {
    /// F-11 AC5: moving the open popup saves its origin (`windowDidMove`), and with
    /// "Popup at: Last position" it reopens there. Moves while it is closed aren't saved.
    @Test func testMovedPanelSavesLastOrigin() async {
        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("moved")
        let settings = harness.environment.settings
        settings.popupPosition = .lastPosition
        await harness.openPopup()
        #expect(settings.lastPopupOrigin == nil, "placing the panel before it is shown saves nothing")

        let moved = NSPoint(x: 321, y: 123)
        harness.popup.panel.setFrameOrigin(moved)
        await harness.waitUntil { settings.lastPopupOrigin == moved }
        #expect(settings.lastPopupOrigin == moved)

        harness.popup.close(reason: .escape)
        harness.popup.panel.setFrameOrigin(NSPoint(x: 10, y: 10))
        #expect(settings.lastPopupOrigin == moved, "a hidden panel's moves aren't saved")

        harness.screens.mouse = CGPoint(x: 1200, y: 100) // the mouse elsewhere changes nothing
        await harness.openPopup()
        #expect(harness.popup.panel.frame.origin == moved)
        await harness.tearDown()
    }

    /// F-49 with the real panel: a live resize to 600 × 400 is saved when it ends and
    /// the popup reopens at that size; the panel can't be resized below three rows;
    /// with "Maximum visible rows" = 5 it opens five rows tall at the saved width.
    @Test func testResizeSavedAndMinimumEnforced() async {
        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("resize me")
        let settings = harness.environment.settings
        let panel = harness.popup.panel
        await harness.openPopup()
        let chrome = PopupSizing.Chrome(settings: settings)
        #expect(panel.minSize == PopupSizing.minimumSize(chrome: chrome))
        #expect(panel.frame.size == SettingsDefaults.popupSize)

        var frame = panel.frame
        frame.size = CGSize(width: 600, height: 400)
        panel.setFrame(frame, display: false)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: panel)
        #expect(settings.popupFrame?.size == CGSize(width: 600, height: 400))

        harness.popup.close(reason: .escape)
        await harness.openPopup()
        #expect(panel.frame.size == CGSize(width: 600, height: 400))

        harness.popup.close(reason: .escape)
        settings.maxVisibleRows = 5
        await harness.openPopup()
        #expect(panel.frame.size == PopupSizing.openingSize(saved: CGSize(width: 600, height: 400), maxVisibleRows: 5, chrome: chrome))
        #expect(panel.frame.height == PopupLayout.chromeHeight(showHeader: true, showSearchField: true, showFooter: true) + 5 * PopupLayout
            .rowHeight)
        await harness.tearDown()
    }

    /// NFR-04, EC-02: thumbnails drawn while the popup is open are decoded into the
    /// popup's cost-limited cache, and closing the popup purges them.
    @Test func testCloseDropsDecodedThumbnails() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        let png = try #require(PerfFixtures.png(size: PixelSize(width: 1920, height: 1080), seed: 77))
        let id = await harness.copyImage(png)
        #expect(id != nil)
        await harness.openPopup()
        let thumbnails = harness.popup.thumbnails
        #expect(thumbnails.costLimit == 20 * 1_048_576)
        await harness.waitUntil { thumbnails.storedCount == 1 }
        #expect(thumbnails.storedCount == 1, "the image row's thumbnail was decoded")
        #expect(thumbnails.storedCost > 0)

        harness.popup.close(reason: .escape)
        #expect(thumbnails.storedCount == 0)
        #expect(thumbnails.storedCost == 0)
        await harness.tearDown()
    }
}

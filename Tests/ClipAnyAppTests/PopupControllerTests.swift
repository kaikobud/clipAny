import AppKit
import ClipPopupUI
import ClipSettings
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
}

import AppKit
import ClipPopupUI
import Testing
@testable import ClipAnyApp

extension PopupCoordinatorTests {
    /// A second click on the menu bar icon closes the popup as the icon's close,
    /// not the hotkey's (T-117: the log named it "hotkey").
    @Test func testStatusClickClosesWithStatusItemReason() async {
        let harness = EnvironmentHarness()
        await harness.start()

        harness.environment.popupCoordinator.statusItemPrimaryClick(anchor: .zero)
        #expect(harness.popup.isOpen)
        harness.environment.popupCoordinator.statusItemPrimaryClick(anchor: .zero)

        #expect(!harness.popup.isOpen)
        #expect(harness.popup.lastCloseReason == .statusItem)
        await harness.tearDown()
    }
}

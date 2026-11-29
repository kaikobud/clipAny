import AppKit
import XCTest

extension AccessibilityAuditUITests {
    /// T-111: the lasting notice that macOS doesn't let clipAny read the clipboard, with
    /// its "Open System Settings" button, in every appearance. The state is faked with
    /// `-ClipAnyUITestPasteboardAccess deny`; no system setting is changed.
    func testPasteboardAccessNoticePassesAudit() throws {
        for appearance in ["light", "dark", "highContrastLight", "highContrastDark"] {
            let arguments = [
                "-previewAutoOpen", "<false/>", "-ClipAnyUITestAppearance", appearance, "-ClipAnyUITestPasteboardAccess", "deny",
            ]
            let harness = UITestApp(seed: ["kept item"], extraArguments: arguments + SettingsTabs.englishArguments)
            harness.launch()
            defer { harness.tearDown() }
            XCTAssertTrue(harness.waitForRowCount(1))
            harness.pasteboard.clearContents()
            harness.pasteboard.setString("copied while denied", forType: .string)
            let notice = harness.app.staticTexts["popupNotice"]
            XCTAssertTrue(notice.waitForExistence(timeout: 5), "\(appearance): the notice is shown")
            let text = AuditFilter.text(of: notice)
            XCTAssertTrue(text.hasPrefix("macOS doesn't let clipAny read the clipboard"), text)
            XCTAssertTrue(harness.app.buttons["popupNoticeAction"].exists, "\(appearance): Open System Settings")
            try audit(harness, "\(appearance): clipboard access notice")
        }
    }
}

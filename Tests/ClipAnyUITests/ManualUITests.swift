import AppKit
import XCTest

/// Checks that need a person, a signed build or real system permissions (ADR-0012 §9).
/// They run only in the **Manual** test plan and only when `CLIPANY_MANUAL=1` is set
/// in the scheme's test environment; everywhere else they skip with the steps to do
/// by hand. They are listed in the release checklist (T-089).
final class ManualUITests: XCTestCase {
    private func requireManualRun(_ steps: String) throws {
        guard ProcessInfo.processInfo.environment["CLIPANY_MANUAL"] == "1" else {
            throw XCTSkip("Manual check. Set CLIPANY_MANUAL=1 and run the Manual plan. Steps: \(steps)")
        }
    }

    /// F-54 AC1 (T-037), guided, on a signed build in /Applications. The tester opens
    /// Settings from the menu bar icon (right-click › Settings…) and turns on "Launch at
    /// login"; the test waits up to 2 minutes for the toggle to read on, so the
    /// registration needed no approval. Then, by hand: log out and in; clipAny is
    /// running and listed in System Settings › General › Login Items.
    @MainActor
    func testLaunchAtLoginRegistersOnSignedBuild() throws {
        try requireManualRun(
            "Install a signed build in /Applications; Settings › General › Launch at login on; log out and in; "
                + "clipAny runs and is listed in System Settings › General › Login Items."
        )
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        let toggle = app.windows["settingsWindow"].descendants(matching: .any)["launchAtLoginToggle"]
        let isOn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 1"), object: toggle)
        XCTAssertEqual(XCTWaiter().wait(for: [isOn], timeout: 120), .completed, "Launch at login did not turn on")
    }

    /// F-08 AC1 (T-038), guided: real global hotkeys can't be pressed by automation.
    /// The tester puts another app in full screen and presses ⇧⌘C within 2 minutes;
    /// the popup must appear over it.
    @MainActor
    func testHotkeyOverFullScreenAppOpensPopup() throws {
        try requireManualRun("Launch clipAny, make another app full screen, press ⇧⌘C: the popup opens over it.")
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.windows["popupPanel"].waitForExistence(timeout: 120), "⇧⌘C did not open the popup")
    }

    /// NFR-12, F-22 AC2, F-24 AC4 (T-039) with the real TCC state, guided. Before:
    /// `tccutil reset Accessibility com.clipany.app.debug`. The Debug build runs in UI-test
    /// mode with the **real** Accessibility check (no fake): launch, copy, ↩ and ⌥↩
    /// must show no system prompt (the tester watches); ⌥↩ shows clipAny's sheet.
    /// Clicking "Grant access…" must then show the system prompt (the tester confirms
    /// and denies it).
    @MainActor
    func testFreshInstallNoTCCPromptUntilGrantAccess() throws {
        try requireManualRun(
            "tccutil reset Accessibility com.clipany.app.debug; watch for the system prompt: none on launch, copy, ↩, ⌥↩; "
                + "⌥↩ shows clipAny's sheet; clicking Grant access… shows the system prompt."
        )
        let harness = UITestApp(seed: ["manual tcc item"])
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.searchField.waitForExistence(timeout: 10))
        harness.pasteboard.clearContents()
        harness.pasteboard.setString("manual copy", forType: .string)
        XCTAssertTrue(harness.row(containing: "manual copy").waitForExistence(timeout: 5))
        harness.searchField.typeKey(.return, modifierFlags: [])
        harness.app.terminate()
        harness.app.launch()
        XCTAssertTrue(harness.searchField.waitForExistence(timeout: 10))
        harness.searchField.typeKey(.return, modifierFlags: .option)
        let sheet = harness.app.windows["accessibilityExplainer"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "⌥↩ shows clipAny's explanation, not the system prompt")
        sheet.buttons["grantAccessButton"].click()
        // The tester confirms that the system Accessibility prompt is now shown.
    }

    /// F-61 AC1 (T-047), guided: Universal Clipboard needs a second Apple device
    /// signed into the same Apple Account, with Handoff on. The tester turns on
    /// Settings › Ignore › "Ignore copies from other devices" in the running app, then
    /// copies text on the iPhone within 2 minutes; no item may appear. With the
    /// toggle off, the next iPhone copy appears with the source "Other device" (EC-20).
    @MainActor
    func testUniversalClipboardCopyIgnoredWhenToggleOn() throws {
        try requireManualRun(
            "Settings › Ignore › Ignore copies from other devices on; copy text on an iPhone signed into the same "
                + "Apple Account: no new item. Toggle off and copy again: a new item whose source is “Other device”."
        )
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        let toggle = app.windows["settingsWindow"].descendants(matching: .any)["ignoreRemoteDevicesToggle"]
        let isOn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 1"), object: toggle)
        XCTAssertEqual(XCTWaiter().wait(for: [isOn], timeout: 120), .completed, "the toggle was not turned on")
        // The tester now copies on the iPhone and confirms that no item appears.
    }

    /// F-17 AC4 (T-053), guided: a real input method can't be driven by automation.
    /// With the popup open (seeded, test pasteboard and data), the tester switches to
    /// a Japanese input source, types "nihon", converts with Space and confirms with
    /// ↩ within 2 minutes. The query must hold the converted characters, the popup
    /// stays open and the matching item is listed; ↩ during the conversion selects
    /// nothing (EC-21).
    @MainActor
    func testJapaneseIMEConversionCommitsIntoQuery() throws {
        try requireManualRun(
            "With the popup open, switch to Japanese (Romaji) input, type “nihon”, press Space to convert to 日本 "
                + "and ↩ to confirm: the field reads 日本, the item “日本語のメモ” is listed and the popup stays open."
        )
        let harness = UITestApp(seed: ["日本語のメモ", "english note"])
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.searchField.waitForExistence(timeout: 10))
        let committed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "日本"), object: harness.searchField)
        XCTAssertEqual(XCTWaiter().wait(for: [committed], timeout: 120), .completed, "the conversion did not reach the query")
        XCTAssertTrue(harness.waitForRowCount(1), "the converted query filters the list")
        XCTAssertTrue(harness.searchField.exists, "the popup stays open after ↩ confirms the conversion")
    }

    /// F-12 AC1 (T-055), guided: needs a second display. With "Popup at: Centre of
    /// the screen" and "Screen: Active screen", the tester moves the mouse onto a
    /// display other than the main one within 2 minutes; the popup is then opened
    /// and must be centred on that display.
    @MainActor
    func testScreenCentreOpensOnTheDisplayWithTheMouse() throws {
        try requireManualRun("Connect a second display and move the mouse onto it: the popup opens centred on that display.")
        guard let main = NSScreen.screens.first, NSScreen.screens.count >= 2 else {
            throw XCTSkip("Needs two displays.")
        }
        let harness = UITestApp(seed: ["display check"], openPopup: false, extraArguments: ["-popupPosition", "screenCenter"])
        harness.launch()
        defer { harness.tearDown() }
        var target: NSScreen?
        let deadline = Date().addingTimeInterval(120)
        while target == nil, Date() < deadline {
            target = NSScreen.screens.dropFirst().first { $0.frame.contains(NSEvent.mouseLocation) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        let screen = try XCTUnwrap(target, "the mouse never moved onto another display")
        harness.requestPopup(reason: "the mouse is on another display")
        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout))
        // XCUITest frames have a top-left origin on the main display; Cocoa's is bottom-left.
        let field = harness.searchField.frame
        let centre = CGPoint(x: field.midX, y: main.frame.maxY - field.midY)
        XCTAssertTrue(screen.frame.contains(centre), "the popup is on the display with the mouse")
        XCTAssertEqual(centre.x, screen.visibleFrame.midX, accuracy: 30, "centred on that display")
    }
}

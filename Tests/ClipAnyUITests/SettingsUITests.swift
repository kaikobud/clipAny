import XCTest

/// The Settings window, end to end (T-035).
final class SettingsUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// ⌘, in the popup opens Settings, focused (F-33 AC1); General shows the popup
    /// shortcut recorder, the three in-popup recorders, the paste toggles and the
    /// Search mode menu.
    @MainActor
    func testGeneralTabShowsShortcutRecorders() {
        let harness = UITestApp(seed: ["settings test"])
        harness.launch()
        defer { harness.tearDown() }

        XCTAssertTrue(harness.searchField.waitForExistence(timeout: UITestApp.appearanceTimeout), "the popup did not open")
        harness.typeKey(",", modifierFlags: .command)

        let window = harness.app.windows["settingsWindow"]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "⌘, did not open Settings")
        XCTAssertTrue(harness.app.wait(for: .runningForeground, timeout: 5), "Settings activates clipAny (F-33 AC1)")
        XCTAssertTrue(harness.searchField.waitForNonExistence(timeout: 5), "the popup closes when Settings opens")
        for name in ["togglePopup", "deleteItem", "pinItem", "togglePreview"] {
            let recorder = window.descendants(matching: .any)["shortcutRecorder.\(name)"]
            XCTAssertTrue(recorder.waitForExistence(timeout: 5), "missing recorder \(name)")
        }
        XCTAssertTrue(window.descendants(matching: .any)["autoPasteToggle"].exists)
        XCTAssertTrue(window.descendants(matching: .any)["alwaysPlainToggle"].exists)
        XCTAssertTrue(window.descendants(matching: .any)["searchModePicker"].exists, "missing the Search mode menu (F-15)")
    }
}

@MainActor
extension SettingsUITests {
    /// The controls of Storage, Appearance, Ignore and Advanced are present (T-036,
    /// T-045…T-047, T-051, T-052).
    func testStorageIgnoreAndAdvancedTabsShowControls() {
        let harness = UITestApp(openPopup: false, openSettings: true)
        harness.launch()
        defer { harness.tearDown() }

        let window = harness.app.windows["settingsWindow"]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "the Settings window did not open")
        let tabs: [(String, [String])] = [
            (
                "Storage",
                [
                    "saveTextToggle", "saveImagesToggle", "saveFilesToggle", "historySizeField", "historySizeStepper", "sortOrderPicker",
                    "databaseSize",
                ]
            ),
            ("Appearance", ["highlightStylePicker"]),
            (
                "Ignore",
                [
                    "appFilterMode", "addAppButton", "builtInType", "ignoredTypesList", "newTypeField", "ignoreRemoteDevicesToggle",
                    "ignoredRegexList", "newRegexField",
                ]
            ),
            ("Advanced", ["pauseToggle", "checkIntervalField", "confirmClearToggle", "eraseAllDataButton"]),
        ]
        for (tab, identifiers) in tabs {
            selectTab(tab, in: window)
            for identifier in identifiers {
                XCTAssertTrue(
                    window.descendants(matching: .any)[identifier].firstMatch.waitForExistence(timeout: 5),
                    "\(tab): missing \(identifier)"
                )
            }
        }
    }

    /// SwiftUI's macOS `TabView` exposes its tabs as radio buttons of a tab group.
    private func selectTab(_ title: String, in window: XCUIElement) {
        let candidates = [window.radioButtons[title], window.tabs[title], window.buttons[title]]
        guard let tab = candidates.first(where: { $0.waitForExistence(timeout: 2) }) else {
            XCTFail("no tab \(title)")
            return
        }
        tab.click()
    }
}

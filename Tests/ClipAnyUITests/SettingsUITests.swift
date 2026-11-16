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

        // F-33 AC1, sampled every 50 ms right after ⌘,: Settings is shown and clipAny
        // is active. A person's app taking activation back a moment later doesn't undo it.
        XCTAssertTrue(harness.showsSettingsInForeground(within: 5), "⌘, opens Settings and activates clipAny (F-33 AC1)")
        XCTAssertTrue(harness.searchField.waitForNonExistence(timeout: UITestApp.appearanceTimeout), "the popup closes when Settings opens")

        XCTAssertTrue(harness.ensureSettingsFront(), "Settings isn't shown")
        let identifiers = ["togglePopup", "deleteItem", "pinItem", "togglePreview"].map { "shortcutRecorder.\($0)" }
            + ["autoPasteToggle", "alwaysPlainToggle", "searchModePicker"]
        for identifier in identifiers {
            XCTAssertNotNil(harness.settingsElement(identifier), "General: missing \(identifier)")
        }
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

        let window = harness.settingsWindow
        XCTAssertTrue(harness.ensureSettingsFront(), "the Settings window did not open")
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
            selectTab(tab, in: window, harness: harness)
            XCTAssertTrue(harness.ensureSettingsFront(), "\(tab): Settings isn't shown")
            for identifier in identifiers {
                XCTAssertNotNil(harness.settingsElement(identifier), "\(tab): missing \(identifier)")
            }
        }
    }

    /// SwiftUI's macOS `TabView` exposes its tabs as radio buttons or tabs of a tab
    /// group (it varies by macOS version). Settings is brought to the front first, so
    /// the click can only land on clipAny's window.
    private func selectTab(_ title: String, in window: XCUIElement, harness: UITestApp) {
        XCTAssertTrue(harness.ensureSettingsFront(), "\(title): Settings isn't shown")
        let candidates = [window.radioButtons[title], window.tabs[title], window.buttons[title]]
        let deadline = Date().addingTimeInterval(UITestApp.appearanceTimeout)
        var tab = candidates.first(where: \.exists)
        while tab == nil, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            tab = candidates.first(where: \.exists)
        }
        guard let tab else {
            XCTFail("no tab \(title)")
            return
        }
        tab.click()
    }
}

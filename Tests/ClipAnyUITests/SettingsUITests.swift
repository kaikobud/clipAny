import XCTest

/// The Settings window, end to end (T-035).
final class SettingsUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    /// ⌘, in the popup opens Settings, focused (F-33 AC1); General shows the popup
    /// shortcut recorder, the three in-popup recorders, the paste toggles, the
    /// Search mode menu, the notification controls (T-070) and the update controls (T-072).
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
        let identifiers = ["togglePopup", "deleteItem", "pinItem", "protectItem", "togglePreview"].map { "shortcutRecorder.\($0)" }
            + ["historyCyclingToggle", "autoPasteToggle", "alwaysPlainToggle", "searchModePicker", "notificationsToggle"]
            + ["openNotificationSettingsButton", "autoCheckUpdatesToggle", "checkForUpdatesButton"]
        for identifier in identifiers {
            XCTAssertNotNil(harness.settingsElement(identifier, in: "General"), "General: missing \(identifier)")
        }
    }
}

@MainActor
extension SettingsUITests {
    /// The controls of Storage, Appearance, Pins, Ignore and Advanced are present
    /// (T-036, T-045…T-047, T-051…T-053, T-055, T-056, T-058, T-062, T-063, T-064, T-065, T-066, T-067, T-068).
    func testStorageIgnoreAndAdvancedTabsShowControls() {
        let harness = UITestApp(openPopup: false, openSettings: true)
        harness.launch()
        defer { harness.tearDown() }

        XCTAssertTrue(harness.ensureSettingsFront(), "the Settings window did not open")
        for (tab, identifiers) in Self.controlsByTab {
            XCTAssertTrue(harness.selectSettingsTab(tab), "the \(tab) tab isn't selected")
            for identifier in identifiers {
                XCTAssertNotNil(harness.settingsElement(identifier, in: tab), "\(tab): missing \(identifier)")
            }
        }
    }

    /// Regression check for the tab under test (Gate 3, attempt 4). Re-establishing
    /// Settings (popup → Settings button) keeps the selected tab; and when another
    /// tab ends up showing, as when a tab click doesn't take effect, a lookup selects
    /// the tab under test again instead of waiting on the wrong one.
    func testLookupKeepsTheTabUnderTest() {
        let harness = UITestApp(openPopup: false, openSettings: true)
        harness.launch()
        defer { harness.tearDown() }
        XCTAssertTrue(harness.ensureSettingsFront(), "the Settings window did not open")
        XCTAssertTrue(harness.selectSettingsTab("Advanced"), "the Advanced tab isn't selected")
        XCTAssertNotNil(harness.settingsElement("pauseToggle", in: "Advanced"), "Advanced: missing pauseToggle")

        XCTAssertTrue(harness.reestablishSettings(reason: "regression check"), "Settings isn't shown after re-establishing")
        XCTAssertTrue(harness.isSettingsTabSelected("Advanced"), "re-establishing Settings changed the tab")

        // Settings ends up on General while the test is on Advanced.
        harness.requestSettings(onTab: "general", reason: "regression check: put Settings on General")
        let switched = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in harness.isSettingsTabSelected("General") }, object: nil)
        XCTAssertEqual(
            XCTWaiter().wait(for: [switched], timeout: UITestApp.appearanceTimeout),
            .completed,
            "Settings didn't switch to General"
        )
        XCTAssertNotNil(harness.settingsElement("pauseToggle", in: "Advanced"), "Advanced: missing pauseToggle after the tab was lost")
        XCTAssertTrue(harness.isSettingsTabSelected("Advanced"))
    }

    /// The controls each tab must show.
    static let controlsByTab: [(String, [String])] = [
        (
            "Storage",
            [
                "saveTextToggle", "saveImagesToggle", "saveFilesToggle", "historySizeField", "historySizeStepper", "sortOrderPicker",
                "databaseSize", "expiryToggle", "expiryDaysField", "expiryDaysStepper",
            ]
        ),
        (
            "Appearance",
            [
                "popupPositionPicker",
                "popupScreenPicker",
                "pinPlacementPicker",
                "showMenuBarIconToggle",
                "menuBarIconStylePicker",
                "showRecentCopyToggle",
                "recentCopyLengthStepper",
                "showAppIconsToggle",
                "imageHeightStepper",
                "showSpecialSymbolsToggle",
                "showHexSwatchToggle",
                "maxVisibleRowsStepper",
                "previewAutoOpenToggle",
                "previewDelayStepper",
                "highlightStylePicker",
                "searchFieldVisibilityPicker",
                "showHeaderToggle",
                "showFooterToggle",
            ]
        ),
        ("Pins", ["pinsEmptyState"]),
        (
            "Ignore",
            [
                "appFilterMode", "addAppButton", "builtInType", "ignoredTypesList", "newTypeField", "ignoreRemoteDevicesToggle",
                "ignoredRegexList", "newRegexField",
            ]
        ),
        (
            "Advanced",
            [
                "pauseToggle",
                "checkIntervalField",
                "confirmClearToggle",
                "clearOnQuitToggle",
                "clearSystemClipboardToggle",
                "eraseAllDataButton",
                "secureDeletionNote",
            ]
        ),
    ]
}

import AppKit
import ClipSettings
import ClipShared
import Testing
@testable import ClipSettingsUI

@MainActor
struct AppearanceSettingsModelTests {
    private let settings = TestSettings()

    /// F-16: "Highlight matches" (default Bold) writes the setting the popup reads.
    @Test func testHighlightMenuWritesSetting() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(model.highlightStyle == .bold)
        model.highlightStyle = .colour
        #expect(settings.store.highlightStyle == .colour)
        let titles = HighlightStyle.allCases.map(AppearanceSettingsModel.title(of:))
        #expect(titles == ["Bold", "Italic", "Underline", "Colour"])
    }

    /// F-17: "Show search field" (default Always) writes the setting the popup reads.
    @Test func testSearchFieldVisibilityMenuWritesSetting() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(model.searchFieldVisibility == .always)
        model.searchFieldVisibility = .duringSearch
        #expect(settings.store.searchFieldVisibility == .duringSearch)
        let titles = SearchFieldVisibility.allCases.map(AppearanceSettingsModel.title(of:))
        #expect(titles == ["Always", "During search"])
    }

    /// F-11, F-12: "Popup at" (default Mouse pointer) and "Screen" (default Active
    /// screen, then each connected display by name) write the settings placement
    /// reads. A chosen display that was disconnected stays listed.
    @Test func testPopupPositionAndScreenMenusWriteSettings() {
        let connected = [ConnectedDisplay(id: 1, name: "Built-in Display"), ConnectedDisplay(id: 2, name: "Studio Display")]
        let model = AppearanceSettingsModel(settings: settings.store) { connected }
        #expect(model.popupPosition == .cursor)
        #expect(model.popupScreen == .active)
        #expect(!model.usesScreenChoice)
        let positions = PopupPositionSetting.allCases.map(AppearanceSettingsModel.title(of:))
        #expect(positions == ["Mouse pointer", "Menu bar icon", "Centre of the active window", "Centre of the screen", "Last position"])

        model.popupPosition = .screenCenter
        #expect(settings.store.popupPosition == .screenCenter)
        #expect(model.usesScreenChoice)
        model.popupPosition = .lastPosition
        #expect(model.usesScreenChoice)

        #expect(model.screenOptions.map(\.choice) == [.active, .display(1), .display(2)])
        #expect(model.screenOptions.map(\.title) == ["Active screen", "Built-in Display", "Studio Display"])
        model.popupScreen = .display(2)
        #expect(settings.store.popupScreen == .display(2))

        settings.store.popupScreen = .display(7)
        #expect(model.screenOptions.map(\.choice) == [.active, .display(1), .display(2), .display(7)])
        #expect(model.screenOptions.last?.title == "Disconnected display (using the active screen)")
        #expect(!ConnectedDisplay.current().isEmpty || NSScreen.screens.isEmpty)
    }

    /// F-27: "Pinned items" (default at the top) writes the setting the popup follows live.
    @Test func testPinPlacementMenuWritesSetting() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(model.pinPlacement == .top)
        model.pinPlacement = .bottom
        #expect(settings.store.pinPlacement == .bottom)
        let titles = PinPlacement.allCases.map(AppearanceSettingsModel.title(of:))
        #expect(titles == ["At the top", "At the bottom"])
    }

    /// F-31 AC3: "Open the preview automatically" (default on) and its delay (default
    /// 1,500 ms, clamped to 200…10,000) write the settings the preview reads.
    @Test func testPreviewAutoOpenAndDelayWriteSettings() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(model.previewAutoOpen)
        #expect(model.previewDelayMs == 1500)

        model.previewAutoOpen = false
        #expect(!settings.store.previewAutoOpen)
        model.previewDelayMs = 2500
        #expect(settings.store.previewDelayMs == 2500)
        model.previewDelayMs = 50
        #expect(model.previewDelayMs == 200)
        #expect(AppearanceSettingsModel.previewDelayRange == 200 ... 10000)
    }

    /// F-32 AC2: "Show app icons" is off by default and writes the setting the rows read.
    @Test func testShowAppIconsWritesSetting() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(!model.showAppIcons)
        model.showAppIcons = true
        #expect(settings.store.showAppIcons)
        model.showAppIcons = false
        #expect(!settings.store.showAppIcons)
    }

    /// F-53: "Show title (header)" and "Show footer" (both on by default) write the
    /// settings the popup reads.
    @Test func testHeaderAndFooterToggles() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(model.showHeader)
        #expect(model.showFooter)
        model.showHeader = false
        model.showFooter = false
        #expect(!settings.store.showHeader)
        #expect(!settings.store.showFooter)
    }

    /// F-51, F-52, F-06: "Image height" (default 40, clamped to 16–200), "Show special
    /// symbols" (default off) and "Show HEX colour swatch" (default on) write the
    /// settings the popup's rows read.
    @Test func testRowRenderingSettings() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(model.imageHeight == 40)
        #expect(!model.showSpecialSymbols)
        #expect(model.showHexSwatch)
        model.imageHeight = 100
        model.showSpecialSymbols = true
        model.showHexSwatch = false
        #expect(settings.store.imageHeight == 100)
        #expect(settings.store.showSpecialSymbols)
        #expect(!settings.store.showHexSwatch)
        model.imageHeight = 8
        #expect(model.imageHeight == 16)
        #expect(AppearanceSettingsModel.imageHeightRange == 16 ... 200)
    }

    /// F-46, F-47: "Show menu bar icon" (on by default) and "Menu bar icon" (the
    /// clipAny glyph by default) write the settings the status item follows; each
    /// style has a title and a template glyph.
    @Test func testMenuBarIconSettings() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(model.showMenuBarIcon)
        #expect(model.menuBarIconStyle == .clipAny)
        model.showMenuBarIcon = false
        model.menuBarIconStyle = .stack
        #expect(!settings.store.showMenuBarIcon)
        #expect(settings.store.menuBarIconStyle == .stack)
        #expect(MenuBarIconStyle.allCases.map(AppearanceSettingsModel.title(of:)) == ["Standard", "Clipboard", "Paperclip", "Stack"])
        for style in MenuBarIconStyle.allCases {
            #expect(AppearanceSettingsModel.image(of: style)?.isTemplate == true)
        }
    }

    /// F-48: "Show recent copy in menu bar" is off by default; its length is 20,
    /// clamped to 5…60.
    @Test func testRecentCopySettings() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(!model.showRecentCopy)
        #expect(model.recentCopyLength == 20)
        model.showRecentCopy = true
        model.recentCopyLength = 30
        #expect(settings.store.showRecentCopy)
        #expect(settings.store.recentCopyLength == 30)
        model.recentCopyLength = 2
        #expect(model.recentCopyLength == 5)
        #expect(AppearanceSettingsModel.recentCopyLengthRange == 5 ... 60)
    }

    /// F-50: "Maximum visible rows" is unlimited (0) by default; the stepper goes
    /// 0 → 3 → … → 100 and from 3 back to 0, never 1 or 2.
    @Test func testMaxVisibleRowsStepsBetweenUnlimitedAndThree() {
        let model = AppearanceSettingsModel(settings: settings.store)
        #expect(model.maxVisibleRows == 0)
        #expect(model.maxVisibleRowsTitle == "Maximum visible rows: unlimited")
        model.maxVisibleRows = 1 // one step up from 0
        #expect(model.maxVisibleRows == 3)
        #expect(model.maxVisibleRowsTitle == "Maximum visible rows: 3")
        model.maxVisibleRows = 4
        #expect(settings.store.maxVisibleRows == 4)
        model.maxVisibleRows = 3
        model.maxVisibleRows = 2 // one step down from 3
        #expect(model.maxVisibleRows == 0)
        model.maxVisibleRows = 101
        #expect(model.maxVisibleRows == 100)
        #expect(AppearanceSettingsModel.maxVisibleRowsRange == 0 ... 100)
    }
}

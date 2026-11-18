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
}

import Foundation
import Testing

/// F-01 AC2 baseline: `LSUIElement` keeps the app out of the Dock and the app switcher.
struct InfoPlistTests {
    @Test func testLSUIElementIsTrue() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
    }

    /// F-56: the built app is English only (human decision of 2026-11-26): its only
    /// language folder is `en.lproj`, so macOS shows it, and the frameworks inside it, in
    /// English whatever the system's language.
    @Test func testAppIsEnglishOnly() {
        #expect(Bundle.main.localizations == ["en"])
        #expect(Bundle.main.developmentLocalization == "en")
    }
}

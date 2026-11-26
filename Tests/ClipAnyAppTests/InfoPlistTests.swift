import AppKit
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

    /// T-105: the built app has its own icon at every macOS size (16 to 512 pt, at 1x
    /// and 2x) in its asset catalog, compiled from `AppIcon.appiconset`, and the
    /// `AppIcon.icns` that Info.plist names. (Xcode 27 puts only some sizes in the `.icns`;
    /// the asset catalog has them all.)
    @Test func testAppIconPresent() throws {
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String == "AppIcon")
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String == "AppIcon")
        #expect(Bundle.main.url(forResource: "AppIcon", withExtension: "icns") != nil)
        let image = try #require(Bundle.main.image(forResource: "AppIcon"))
        let widths = Set(image.representations.map(\.pixelsWide))
        #expect(widths.isSuperset(of: [16, 32, 64, 128, 256, 512, 1024]), "pixel widths: \(widths.sorted())")
    }

    /// T-105: the copyright line names the holder the maintainer gave and the MIT licence.
    @Test func testCopyrightNamesTheMITLicence() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String
            == "Copyright © 2026 Binary Code Lab. MIT License.")
    }
}

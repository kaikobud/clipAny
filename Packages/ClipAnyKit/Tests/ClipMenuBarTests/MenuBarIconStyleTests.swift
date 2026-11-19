import AppKit
import ClipSettings
import Testing
@testable import ClipMenuBar

/// The four menu bar glyphs (F-47).
@MainActor
struct MenuBarIconStyleTests {
    /// F-47 AC2: every style offered is a template image, so macOS tints it for light
    /// and dark menu bars; and each style has its own glyph and asset name.
    @Test func testAllStylesAreTemplateImages() throws {
        #expect(MenuBarIconStyle.allCases.count == 4)
        var renderings: [Data] = []
        for style in MenuBarIconStyle.allCases {
            let image = try #require(style.templateImage(accessibilityDescription: "clipAny"), "\(style) has no image")
            #expect(image.isTemplate, "\(style) must be a template image")
            #expect(image.accessibilityDescription == "clipAny")
            try renderings.append(#require(image.tiffRepresentation))
        }
        #expect(Set(renderings).count == 4, "every style looks different")
        #expect(Set(MenuBarIconStyle.allCases.map(\.assetName)).count == 4)
        #expect(SettingsDefaults.menuBarIconStyle == .clipAny)
    }
}

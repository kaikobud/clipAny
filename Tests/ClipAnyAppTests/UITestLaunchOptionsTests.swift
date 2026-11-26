import ClipSettings
import Foundation
import Testing
@testable import ClipAnyApp

/// DEBUG UI-test launch options (ADR-0012 §9).
@MainActor
struct UITestLaunchOptionsTests {
    /// `-ClipAnyUITestHistorySize N` starts the wiped settings suite with History
    /// size N, clamped like Settings (the T-077 memory test keeps 1,000 items).
    @Test func testHistorySizeOptionSeedsWipedSuite() {
        // One in-memory suite for the three launches, as the UI tests reuse theirs.
        let suite = InMemoryDefaults.throwaway()
        let mode = ["-ClipAnyUITestMode", "YES"]

        let sized = UITestLaunchOptions(arguments: mode + ["-ClipAnyUITestHistorySize", "2000"], environment: [:])
        #expect(sized.historySize == 2000)
        #expect(SettingsStore(defaults: sized.makeSettingsDefaults(suiteName: suite.suiteName, defaults: suite)).historySize == 2000)

        let clamped = UITestLaunchOptions(arguments: mode + ["-ClipAnyUITestHistorySize", "20000"], environment: [:])
        #expect(SettingsStore(defaults: clamped.makeSettingsDefaults(suiteName: suite.suiteName, defaults: suite)).historySize == 9999)

        let plain = UITestLaunchOptions(arguments: mode, environment: [:])
        #expect(plain.historySize == nil)
        #expect(
            SettingsStore(defaults: plain.makeSettingsDefaults(suiteName: suite.suiteName, defaults: suite)).historySize == 200,
            "wiped back to the default"
        )
        #expect(UITestLaunchOptions(arguments: mode + ["-ClipAnyUITestHistorySize", "many"], environment: [:]).historySize == nil)
    }

    /// `-ClipAnyUITestOpenAbout YES` opens About at launch, but only in UI-test mode (its
    /// throwaway data), never in a normal launch (T-105).
    @Test func testOpenAboutOnlyInUITestMode() {
        #expect(UITestLaunchOptions(arguments: ["-ClipAnyUITestMode", "YES", "-ClipAnyUITestOpenAbout", "YES"], environment: [:])
            .opensAbout)
        #expect(!UITestLaunchOptions(arguments: ["-ClipAnyUITestOpenAbout", "YES"], environment: [:]).opensAbout)
        #expect(!UITestLaunchOptions(arguments: ["-ClipAnyUITestMode", "YES"], environment: [:]).opensAbout)
    }

    /// `-ClipAnyUITestAppearance` (the accessibility audits' light, dark and
    /// high-contrast appearances); unknown values are ignored.
    @Test func testAppearanceOption() {
        func appearance(_ value: String) -> UITestLaunchOptions.Appearance? {
            UITestLaunchOptions(arguments: ["-ClipAnyUITestAppearance", value], environment: [:]).appearance
        }
        #expect(appearance("dark")?.name == .darkAqua)
        #expect(appearance("light")?.name == .aqua)
        #expect(appearance("highContrastLight")?.name == .accessibilityHighContrastAqua)
        #expect(appearance("highContrastDark")?.name == .accessibilityHighContrastDarkAqua)
        #expect(appearance("sepia") == nil)
        #expect(UITestLaunchOptions(arguments: [], environment: [:]).appearance == nil)
    }
}

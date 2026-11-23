import AppKit
import ClipSettings
import ClipShared
import Foundation
import SwiftUI
import Testing
@testable import ClipPopupUI

/// Increase Contrast (NFR-14): the high-contrast highlight colours.
@MainActor
struct IncreaseContrastTests {
    private static let appearances: [NSAppearance.Name] = [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]

    /// With Increase Contrast the selected row is at least 7:1 (WCAG AAA) in light and
    /// dark mode whatever the accent colour is, and a match in the Colour style is also
    /// underlined; without it both look as before.
    @Test func testHighlightUsesHighContrastColours() throws {
        let normal = HighlightColours.selection(increaseContrast: false)
        #expect(normal.background == .selectedContentBackgroundColor)
        #expect(normal.text == .alternateSelectedControlTextColor)

        let high = HighlightColours.selection(increaseContrast: true)
        #expect(high != normal)
        for name in Self.appearances {
            let appearance = try #require(NSAppearance(named: name))
            let ratio = try #require(Self.contrast(high.text, high.background, in: appearance))
            #expect(ratio >= 7, "\(name.rawValue): \(ratio)")
            let onYellow = try #require(Self.contrast(NSColor(Color.black), NSColor(Color.yellow), in: appearance))
            #expect(onYellow >= 7, "\(name.rawValue), a match: \(onYellow)")
        }

        let plain = HighlightRenderer.attributedTitle("hello world", highlights: [6 ..< 9], style: .colour)
        let contrast = HighlightRenderer.attributedTitle("hello world", highlights: [6 ..< 9], style: .colour, increaseContrast: true)
        let plainRun = try #require(plain.runs.first { $0.backgroundColor != nil })
        let contrastRun = try #require(contrast.runs.first { $0.backgroundColor != nil })
        #expect(plainRun.underlineStyle == nil)
        #expect(contrastRun.underlineStyle == .single)
        #expect(contrastRun.backgroundColor == .yellow)
        #expect(contrastRun.foregroundColor == .black)
        #expect(contrast.runs.filter { $0.underlineStyle != nil }.count == 1, "only the match")
    }

    /// The list follows the system setting, also while the popup is open: the workspace
    /// announces the change, and the rows' options are built again.
    @Test func testRowsFollowTheSystemSetting() async {
        let center = NotificationCenter()
        let setting = Setting()
        let contrast = DisplayContrast(read: { setting.isOn }, notificationCenter: center)
        #expect(!contrast.isIncreased)

        let changed = ObservationFlag()
        withObservationTracking {
            _ = contrast.isIncreased
        } onChange: {
            changed.set()
        }
        setting.isOn = true
        center.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        for _ in 0 ..< 200 where !contrast.isIncreased {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(contrast.isIncreased)
        #expect(changed.value, "the open list is redrawn")

        let suite = "test-\(UUID().uuidString)"
        let settings = SettingsStore(defaults: UserDefaults(suiteName: suite) ?? UserDefaults())
        #expect(RowDisplayOptions(settings: settings, increaseContrast: contrast.isIncreased).increaseContrast)
        #expect(!RowDisplayOptions(settings: settings).increaseContrast)
    }

    @MainActor
    private final class Setting {
        var isOn = false
    }

    /// The WCAG contrast ratio of two colours in an appearance.
    private static func contrast(_ first: NSColor, _ second: NSColor, in appearance: NSAppearance) -> Double? {
        var ratio: Double?
        appearance.performAsCurrentDrawingAppearance {
            guard let one = luminance(first), let two = luminance(second) else { return }
            ratio = (max(one, two) + 0.05) / (min(one, two) + 0.05)
        }
        return ratio
    }

    private static func luminance(_ color: NSColor) -> Double? {
        guard let rgb = color.usingColorSpace(.sRGB), rgb.alphaComponent > 0.99 else { return nil }
        func linear(_ value: CGFloat) -> Double {
            let value = Double(value)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }
}

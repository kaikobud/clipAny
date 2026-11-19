import AppKit
import ClipSettings

/// The status item glyphs (F-47). Each style is a template image in the app's asset
/// catalog (`MenuBarIconStyle.assetName`), so macOS tints it for light and dark menu
/// bars (AC2).
@MainActor
public extension MenuBarIconStyle {
    /// The style's glyph as a template image, or `nil` if neither the asset nor the
    /// fallback symbol exists.
    func templateImage(accessibilityDescription: String) -> NSImage? {
        let source = NSImage(named: assetName)
            ?? NSImage(systemSymbolName: fallbackSymbolName, accessibilityDescription: accessibilityDescription)
        guard let image = source?.copy() as? NSImage else { return nil }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }
}

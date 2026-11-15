import AppKit
import ClipSettings

/// The status item glyphs (F-47). Each style is a template image in the app's asset
/// catalog, so macOS tints it for light and dark menu bars.
public extension MenuBarIconStyle {
    /// The asset catalog name of the style's glyph.
    var assetName: String {
        switch self {
        case .clipAny: "MenuBarClipAny"
        case .clipboard: "MenuBarClipboard"
        case .paperclip: "MenuBarPaperclip"
        case .stack: "MenuBarStack"
        }
    }

    /// An SF Symbol used when the asset isn't available (package tests have no asset catalog).
    var fallbackSymbolName: String {
        switch self {
        case .clipAny: "doc.on.clipboard"
        case .clipboard: "clipboard"
        case .paperclip: "paperclip"
        case .stack: "square.stack"
        }
    }

    /// The style's glyph as a template image, or `nil` if neither the asset nor the
    /// fallback symbol exists.
    @MainActor
    func templateImage(accessibilityDescription: String) -> NSImage? {
        let source = NSImage(named: assetName)
            ?? NSImage(systemSymbolName: fallbackSymbolName, accessibilityDescription: accessibilityDescription)
        guard let image = source?.copy() as? NSImage else { return nil }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }
}

import AppKit

/// The colours of the selected row (NFR-14). Matches (F-16): ``HighlightRenderer``.
public struct HighlightColours: Equatable {
    public let background: NSColor
    public let text: NSColor

    /// The selected row: the system's selection colours. With Increase Contrast the
    /// text and text-background colours swapped (black on white in light mode, white
    /// on black in dark mode): the accent colour behind white text can be as low as
    /// about 2:1 (yellow).
    public static func selection(increaseContrast: Bool) -> HighlightColours {
        increaseContrast
            ? HighlightColours(background: .textColor, text: .textBackgroundColor)
            : HighlightColours(background: .selectedContentBackgroundColor, text: .alternateSelectedControlTextColor)
    }
}

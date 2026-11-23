import ClipSettings

/// The Appearance settings a row is drawn with (F-06, F-16, F-32, F-51, F-52). The
/// popup's root view reads them from `SettingsStore` in its body, so a change in
/// Settings redraws the open list at once (F-51 AC2, F-52 AC2).
public struct RowDisplayOptions: Sendable, Equatable {
    /// "Image height" in points (F-51).
    public var imageHeight: Int
    /// "Highlight matches" (F-16).
    public var highlightStyle: HighlightStyle
    /// "Show special symbols" (F-52).
    public var showSpecialSymbols: Bool
    /// "Show HEX colour swatch" (F-06).
    public var showHexSwatch: Bool
    /// "Show app icons" (F-32 AC2).
    public var showAppIcons: Bool
    /// "Increase contrast" in System Settings › Accessibility › Display (NFR-14).
    public var increaseContrast: Bool

    public init(
        imageHeight: Int = SettingsDefaults.imageHeight,
        highlightStyle: HighlightStyle = SettingsDefaults.highlightStyle,
        showSpecialSymbols: Bool = SettingsDefaults.showSpecialSymbols,
        showHexSwatch: Bool = SettingsDefaults.showHexSwatch,
        showAppIcons: Bool = SettingsDefaults.showAppIcons,
        increaseContrast: Bool = false
    ) {
        self.imageHeight = imageHeight
        self.highlightStyle = highlightStyle
        self.showSpecialSymbols = showSpecialSymbols
        self.showHexSwatch = showHexSwatch
        self.showAppIcons = showAppIcons
        self.increaseContrast = increaseContrast
    }

    /// The current settings; reading them registers for observation.
    @MainActor
    public init(settings: SettingsStore, increaseContrast: Bool = false) {
        self.init(
            imageHeight: settings.imageHeight,
            highlightStyle: settings.highlightStyle,
            showSpecialSymbols: settings.showSpecialSymbols,
            showHexSwatch: settings.showHexSwatch,
            showAppIcons: settings.showAppIcons,
            increaseContrast: increaseContrast
        )
    }
}

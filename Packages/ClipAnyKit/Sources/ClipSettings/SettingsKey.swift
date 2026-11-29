/// Every setting `SettingsStore` persists (ADR-0013). The raw value is the
/// `UserDefaults` key. Shortcuts are stored by KeyboardShortcuts under its own keys.
public enum SettingsKey: String, CaseIterable, Sendable {
    /// General
    case autoPaste, alwaysPastePlain, historyCycling, searchMode, notificationsEnabled
    // Storage
    case saveText, saveImages, saveFiles, historySize, sortOrder, maxItemSizeMB, oversizeBehaviour
    case expiryEnabled, expiryDays
    // Appearance
    case popupPosition, popupScreen, pinPlacement, imageHeight, maxVisibleRows, previewAutoOpen, previewDelayMs
    case highlightStyle, showSpecialSymbols, showHexSwatch, showAppIcons, showMenuBarIcon, menuBarIconStyle
    case showRecentCopy, recentCopyLength, searchFieldVisibility, showHeader, showFooter, popupFrame, lastPopupOrigin
    // Ignore
    case ignoredApps, appFilterMode, ignoredTypes, ignoreRemoteDevices, ignoredRegexes
    // Advanced
    case paused, clearOnQuit, clearSystemClipboardOnClear, confirmBeforeClearing, checkIntervalMs
    // Hidden
    case pasteboardExplainerShown
}

/// A setting's value in a form tests and `resetToDefaults` can compare generically.
public enum SettingValue: Sendable, Equatable {
    case bool(Bool)
    case int(Int)
    /// Enum settings, by raw (storage) value.
    case string(String)
    case strings([String])
    /// `NSStringFromRect` / `NSStringFromPoint` form, or `nil` when unset.
    case geometry(String?)
}

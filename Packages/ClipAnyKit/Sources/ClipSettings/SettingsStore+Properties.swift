import ClipShared
import Foundation

// The typed settings, one extension per Settings tab (requirements §5).

// MARK: - General

public extension SettingsStore {
    var autoPaste: Bool {
        get { bool(\.autoPaste, .autoPaste, SettingsDefaults.autoPaste) }
        set { write(\.autoPaste, .autoPaste, newValue) }
    }

    var alwaysPastePlain: Bool {
        get { bool(\.alwaysPastePlain, .alwaysPastePlain, SettingsDefaults.alwaysPastePlain) }
        set { write(\.alwaysPastePlain, .alwaysPastePlain, newValue) }
    }

    var historyCycling: Bool {
        get { bool(\.historyCycling, .historyCycling, SettingsDefaults.historyCycling) }
        set { write(\.historyCycling, .historyCycling, newValue) }
    }

    var searchMode: SearchModeSetting {
        get { choice(\.searchMode, .searchMode, SettingsDefaults.searchMode) }
        set { write(\.searchMode, .searchMode, newValue.rawValue) }
    }

    var notificationsEnabled: Bool {
        get { bool(\.notificationsEnabled, .notificationsEnabled, SettingsDefaults.notificationsEnabled) }
        set { write(\.notificationsEnabled, .notificationsEnabled, newValue) }
    }
}

// MARK: - Storage

public extension SettingsStore {
    var saveText: Bool {
        get { bool(\.saveText, .saveText, SettingsDefaults.saveText) }
        set { write(\.saveText, .saveText, newValue) }
    }

    var saveImages: Bool {
        get { bool(\.saveImages, .saveImages, SettingsDefaults.saveImages) }
        set { write(\.saveImages, .saveImages, newValue) }
    }

    var saveFiles: Bool {
        get { bool(\.saveFiles, .saveFiles, SettingsDefaults.saveFiles) }
        set { write(\.saveFiles, .saveFiles, newValue) }
    }

    /// Clamped to 1…9,999 (F-35 AC3).
    var historySize: Int {
        get { int(\.historySize, .historySize, SettingsDefaults.historySize) }
        set { write(\.historySize, .historySize, SettingsDefaults.clamp(newValue, for: .historySize)) }
    }

    var sortOrder: ClipShared.SortOrder {
        get { choice(\.sortOrder, .sortOrder, SettingsDefaults.sortOrder) }
        set { write(\.sortOrder, .sortOrder, newValue.rawValue) }
    }

    /// Clamped to 1…500.
    var maxItemSizeMB: Int {
        get { int(\.maxItemSizeMB, .maxItemSizeMB, SettingsDefaults.maxItemSizeMB) }
        set { write(\.maxItemSizeMB, .maxItemSizeMB, SettingsDefaults.clamp(newValue, for: .maxItemSizeMB)) }
    }

    var oversizeBehaviour: OversizeBehaviour {
        get { choice(\.oversizeBehaviour, .oversizeBehaviour, SettingsDefaults.oversizeBehaviour) }
        set { write(\.oversizeBehaviour, .oversizeBehaviour, newValue.rawValue) }
    }

    var expiryEnabled: Bool {
        get { bool(\.expiryEnabled, .expiryEnabled, SettingsDefaults.expiryEnabled) }
        set { write(\.expiryEnabled, .expiryEnabled, newValue) }
    }

    /// Clamped to 1…365.
    var expiryDays: Int {
        get { int(\.expiryDays, .expiryDays, SettingsDefaults.expiryDays) }
        set { write(\.expiryDays, .expiryDays, SettingsDefaults.clamp(newValue, for: .expiryDays)) }
    }
}

// MARK: - Appearance

public extension SettingsStore {
    var popupPosition: PopupPositionSetting {
        get { choice(\.popupPosition, .popupPosition, SettingsDefaults.popupPosition) }
        set { write(\.popupPosition, .popupPosition, newValue.rawValue) }
    }

    var popupScreen: ScreenChoice {
        get {
            observe(\.popupScreen)
            return defaults.string(forKey: SettingsKey.popupScreen.rawValue).flatMap(ScreenChoice.init(storageString:))
                ?? SettingsDefaults.popupScreen
        }
        set { write(\.popupScreen, .popupScreen, newValue.storageString) }
    }

    var pinPlacement: PinPlacement {
        get { choice(\.pinPlacement, .pinPlacement, SettingsDefaults.pinPlacement) }
        set { write(\.pinPlacement, .pinPlacement, newValue.rawValue) }
    }

    /// Clamped to 16…200 pt.
    var imageHeight: Int {
        get { int(\.imageHeight, .imageHeight, SettingsDefaults.imageHeight) }
        set { write(\.imageHeight, .imageHeight, SettingsDefaults.clamp(newValue, for: .imageHeight)) }
    }

    /// 0 (unlimited) or 3…100.
    var maxVisibleRows: Int {
        get { int(\.maxVisibleRows, .maxVisibleRows, SettingsDefaults.maxVisibleRows) }
        set { write(\.maxVisibleRows, .maxVisibleRows, SettingsDefaults.clamp(newValue, for: .maxVisibleRows)) }
    }

    var previewAutoOpen: Bool {
        get { bool(\.previewAutoOpen, .previewAutoOpen, SettingsDefaults.previewAutoOpen) }
        set { write(\.previewAutoOpen, .previewAutoOpen, newValue) }
    }

    /// Clamped to 200…10,000 ms.
    var previewDelayMs: Int {
        get { int(\.previewDelayMs, .previewDelayMs, SettingsDefaults.previewDelayMs) }
        set { write(\.previewDelayMs, .previewDelayMs, SettingsDefaults.clamp(newValue, for: .previewDelayMs)) }
    }

    var highlightStyle: HighlightStyle {
        get { choice(\.highlightStyle, .highlightStyle, SettingsDefaults.highlightStyle) }
        set { write(\.highlightStyle, .highlightStyle, newValue.rawValue) }
    }

    var showSpecialSymbols: Bool {
        get { bool(\.showSpecialSymbols, .showSpecialSymbols, SettingsDefaults.showSpecialSymbols) }
        set { write(\.showSpecialSymbols, .showSpecialSymbols, newValue) }
    }

    var showHexSwatch: Bool {
        get { bool(\.showHexSwatch, .showHexSwatch, SettingsDefaults.showHexSwatch) }
        set { write(\.showHexSwatch, .showHexSwatch, newValue) }
    }

    var showAppIcons: Bool {
        get { bool(\.showAppIcons, .showAppIcons, SettingsDefaults.showAppIcons) }
        set { write(\.showAppIcons, .showAppIcons, newValue) }
    }

    var showMenuBarIcon: Bool {
        get { bool(\.showMenuBarIcon, .showMenuBarIcon, SettingsDefaults.showMenuBarIcon) }
        set { write(\.showMenuBarIcon, .showMenuBarIcon, newValue) }
    }

    var menuBarIconStyle: MenuBarIconStyle {
        get { choice(\.menuBarIconStyle, .menuBarIconStyle, SettingsDefaults.menuBarIconStyle) }
        set { write(\.menuBarIconStyle, .menuBarIconStyle, newValue.rawValue) }
    }

    var showRecentCopy: Bool {
        get { bool(\.showRecentCopy, .showRecentCopy, SettingsDefaults.showRecentCopy) }
        set { write(\.showRecentCopy, .showRecentCopy, newValue) }
    }

    /// Clamped to 5…60 characters.
    var recentCopyLength: Int {
        get { int(\.recentCopyLength, .recentCopyLength, SettingsDefaults.recentCopyLength) }
        set { write(\.recentCopyLength, .recentCopyLength, SettingsDefaults.clamp(newValue, for: .recentCopyLength)) }
    }

    var searchFieldVisibility: SearchFieldVisibility {
        get { choice(\.searchFieldVisibility, .searchFieldVisibility, SettingsDefaults.searchFieldVisibility) }
        set { write(\.searchFieldVisibility, .searchFieldVisibility, newValue.rawValue) }
    }

    var showHeader: Bool {
        get { bool(\.showHeader, .showHeader, SettingsDefaults.showHeader) }
        set { write(\.showHeader, .showHeader, newValue) }
    }

    var showFooter: Bool {
        get { bool(\.showFooter, .showFooter, SettingsDefaults.showFooter) }
        set { write(\.showFooter, .showFooter, newValue) }
    }

    /// The popup frame after the user resized it (F-49); `nil` until then.
    var popupFrame: CGRect? {
        get {
            observe(\.popupFrame)
            guard let string = defaults.string(forKey: SettingsKey.popupFrame.rawValue) else { return nil }
            let rect = NSRectFromString(string)
            return rect.width > 0 && rect.height > 0 ? rect : nil
        }
        set { write(\.popupFrame, .popupFrame, newValue.map { NSStringFromRect($0) }) }
    }

    /// The popup origin when it last closed ("Last position", F-11).
    var lastPopupOrigin: CGPoint? {
        get {
            observe(\.lastPopupOrigin)
            return defaults.string(forKey: SettingsKey.lastPopupOrigin.rawValue).map { NSPointFromString($0) }
        }
        set { write(\.lastPopupOrigin, .lastPopupOrigin, newValue.map { NSStringFromPoint($0) }) }
    }
}

// MARK: - Ignore

public extension SettingsStore {
    var ignoredApps: [String] {
        get { strings(\.ignoredApps, .ignoredApps, SettingsDefaults.ignoredApps) }
        set { writeStrings(\.ignoredApps, .ignoredApps, newValue) }
    }

    var appFilterMode: AppFilterMode {
        get { choice(\.appFilterMode, .appFilterMode, SettingsDefaults.appFilterMode) }
        set { write(\.appFilterMode, .appFilterMode, newValue.rawValue) }
    }

    /// The editable ignored types (F-39 AC3). The privacy markers are not in this
    /// list; ``captureRules`` always adds them (F-39 AC2).
    var ignoredTypes: [String] {
        get { strings(\.ignoredTypes, .ignoredTypes, SettingsDefaults.ignoredTypes) }
        set { writeStrings(\.ignoredTypes, .ignoredTypes, newValue) }
    }

    var ignoreRemoteDevices: Bool {
        get { bool(\.ignoreRemoteDevices, .ignoreRemoteDevices, SettingsDefaults.ignoreRemoteDevices) }
        set { write(\.ignoreRemoteDevices, .ignoreRemoteDevices, newValue) }
    }

    var ignoredRegexes: [String] {
        get { strings(\.ignoredRegexes, .ignoredRegexes, SettingsDefaults.ignoredRegexes) }
        set { writeStrings(\.ignoredRegexes, .ignoredRegexes, newValue) }
    }
}

// MARK: - Advanced

public extension SettingsStore {
    var paused: Bool {
        get { bool(\.paused, .paused, SettingsDefaults.paused) }
        set { write(\.paused, .paused, newValue) }
    }

    /// The one-time clipboard privacy explainer was shown and continued (T-111).
    var pasteboardExplainerShown: Bool {
        get { bool(\.pasteboardExplainerShown, .pasteboardExplainerShown, SettingsDefaults.pasteboardExplainerShown) }
        set { write(\.pasteboardExplainerShown, .pasteboardExplainerShown, newValue) }
    }

    var clearOnQuit: Bool {
        get { bool(\.clearOnQuit, .clearOnQuit, SettingsDefaults.clearOnQuit) }
        set { write(\.clearOnQuit, .clearOnQuit, newValue) }
    }

    var clearSystemClipboardOnClear: Bool {
        get { bool(\.clearSystemClipboardOnClear, .clearSystemClipboardOnClear, SettingsDefaults.clearSystemClipboardOnClear) }
        set { write(\.clearSystemClipboardOnClear, .clearSystemClipboardOnClear, newValue) }
    }

    var confirmBeforeClearing: Bool {
        get { bool(\.confirmBeforeClearing, .confirmBeforeClearing, SettingsDefaults.confirmBeforeClearing) }
        set { write(\.confirmBeforeClearing, .confirmBeforeClearing, newValue) }
    }

    /// Clamped to 100…2,000 ms (F-01, NFR-05).
    var checkIntervalMs: Int {
        get { int(\.checkIntervalMs, .checkIntervalMs, SettingsDefaults.checkIntervalMs) }
        set { write(\.checkIntervalMs, .checkIntervalMs, SettingsDefaults.clamp(newValue, for: .checkIntervalMs)) }
    }
}

import ClipShared
import Foundation

/// Generic, key-based access, used by `resetToDefaults` checks and by tests.
public extension SettingsStore {
    /// The property behind each key.
    private static let keyPaths: [SettingsKey: PartialKeyPath<SettingsStore>] = [
        .autoPaste: \.autoPaste, .alwaysPastePlain: \.alwaysPastePlain, .historyCycling: \.historyCycling,
        .searchMode: \.searchMode, .notificationsEnabled: \.notificationsEnabled,
        .saveText: \.saveText, .saveImages: \.saveImages, .saveFiles: \.saveFiles, .historySize: \.historySize,
        .sortOrder: \.sortOrder, .maxItemSizeMB: \.maxItemSizeMB, .oversizeBehaviour: \.oversizeBehaviour,
        .expiryEnabled: \.expiryEnabled, .expiryDays: \.expiryDays,
        .popupPosition: \.popupPosition, .popupScreen: \.popupScreen, .pinPlacement: \.pinPlacement,
        .imageHeight: \.imageHeight, .maxVisibleRows: \.maxVisibleRows, .previewAutoOpen: \.previewAutoOpen,
        .previewDelayMs: \.previewDelayMs, .highlightStyle: \.highlightStyle, .showSpecialSymbols: \.showSpecialSymbols,
        .showHexSwatch: \.showHexSwatch, .showAppIcons: \.showAppIcons, .showMenuBarIcon: \.showMenuBarIcon,
        .menuBarIconStyle: \.menuBarIconStyle, .showRecentCopy: \.showRecentCopy, .recentCopyLength: \.recentCopyLength,
        .searchFieldVisibility: \.searchFieldVisibility, .showHeader: \.showHeader, .showFooter: \.showFooter,
        .popupFrame: \.popupFrame, .lastPopupOrigin: \.lastPopupOrigin,
        .ignoredApps: \.ignoredApps, .appFilterMode: \.appFilterMode, .ignoredTypes: \.ignoredTypes,
        .ignoreRemoteDevices: \.ignoreRemoteDevices, .ignoredRegexes: \.ignoredRegexes,
        .paused: \.paused, .clearOnQuit: \.clearOnQuit, .clearSystemClipboardOnClear: \.clearSystemClipboardOnClear,
        .confirmBeforeClearing: \.confirmBeforeClearing, .checkIntervalMs: \.checkIntervalMs,
        .pasteboardExplainerShown: \.pasteboardExplainerShown,
    ]

    /// The current value of `key`, in the same form as `SettingsDefaults.value(for:)`.
    /// `nil` only if a key had no property (`SettingsDefaultsTests` proves none is missing).
    func value(for key: SettingsKey) -> SettingValue? {
        guard let keyPath = Self.keyPaths[key] else { return nil }
        return Self.settingValue(self[keyPath: keyPath])
    }

    private static func settingValue(_ value: Any) -> SettingValue? {
        switch value {
        case let bool as Bool: .bool(bool)
        case let int as Int: .int(int)
        case let screen as ScreenChoice: .string(screen.storageString)
        case let strings as [String]: .strings(strings)
        case let rect as CGRect?: .geometry(rect.map { NSStringFromRect($0) })
        case let point as CGPoint?: .geometry(point.map { NSStringFromPoint($0) })
        case let choice as any RawRepresentable<String>: .string(choice.rawValue)
        default: nil
        }
    }
}

import ClipShared
import CoreGraphics

/// Defaults and ranges from requirements §5 (values marked (A) are the documented
/// assumptions). `SettingsDefaultsTests` checks them against the §5 table.
public enum SettingsDefaults {
    // General
    public static let autoPaste = false
    public static let alwaysPastePlain = false
    public static let historyCycling = true
    public static let searchMode = SearchModeSetting.exact
    public static let notificationsEnabled = false
    // Storage
    public static let saveText = true
    public static let saveImages = true
    public static let saveFiles = true
    public static let historySize = 200
    public static let sortOrder = ClipShared.SortOrder.lastCopied
    public static let maxItemSizeMB = 50
    public static let oversizeBehaviour = OversizeBehaviour.skip
    public static let expiryEnabled = false
    public static let expiryDays = 30
    // Appearance
    public static let popupPosition = PopupPositionSetting.cursor
    public static let popupScreen = ScreenChoice.active
    public static let pinPlacement = PinPlacement.top
    public static let imageHeight = 40
    public static let maxVisibleRows = 0
    public static let previewAutoOpen = true
    public static let previewDelayMs = 1500
    public static let highlightStyle = HighlightStyle.bold
    public static let showSpecialSymbols = false
    public static let showHexSwatch = true
    public static let showAppIcons = false
    public static let showMenuBarIcon = true
    public static let menuBarIconStyle = MenuBarIconStyle.clipAny
    public static let showRecentCopy = false
    public static let recentCopyLength = 20
    public static let searchFieldVisibility = SearchFieldVisibility.always
    public static let showHeader = true
    public static let showFooter = true
    /// The popup size before the user resizes it (F-49); `popupFrame` is unset until then.
    public static let popupSize = CGSize(width: 450, height: 500)
    // Ignore
    public static let ignoredApps: [String] = []
    public static let appFilterMode = AppFilterMode.ignoreListed
    /// The editable defaults (F-39). The privacy markers are separate and permanent
    /// (`CaptureRules.alwaysIgnoredTypes`).
    public static let ignoredTypes = [
        "com.agilebits.onepassword", // 1Password
        "com.typeit4me.clipping", // TypeIt4Me
        "de.petermaurer.TransientPasteboardType", // Peter Maurer's transient type
        "Pasteboard generator type",
        "net.antelle.keeweb", // KeeWeb
    ]
    public static let ignoreRemoteDevices = false
    public static let ignoredRegexes: [String] = []
    // Advanced
    public static let paused = false
    /// The one-time clipboard privacy explainer has not been shown (T-111, hidden).
    public static let pasteboardExplainerShown = false
    public static let clearOnQuit = false
    public static let clearSystemClipboardOnClear = false
    public static let confirmBeforeClearing = true
    public static let checkIntervalMs = 500

    // Ranges (ADR-0013). Values outside are clamped on write and on read.
    public static let historySizeRange = 1 ... 9999
    public static let maxItemSizeMBRange = 1 ... 500
    public static let expiryDaysRange = 1 ... 365
    public static let imageHeightRange = 16 ... 200
    /// `maxVisibleRows` is 0 (unlimited) or within this range.
    public static let maxVisibleRowsRange = 3 ... 100
    public static let previewDelayMsRange = 200 ... 10000
    public static let recentCopyLengthRange = 5 ... 60
    public static let checkIntervalMsRange = 100 ... 2000

    /// The default of every key, in generic form (`SettingsDefaultsTests` checks that
    /// every `SettingsKey` has one).
    public static func value(for key: SettingsKey) -> SettingValue? {
        genericValues[key]
    }

    private static let genericValues: [SettingsKey: SettingValue] = [
        .autoPaste: .bool(autoPaste), .alwaysPastePlain: .bool(alwaysPastePlain),
        .historyCycling: .bool(historyCycling), .searchMode: .string(searchMode.rawValue),
        .notificationsEnabled: .bool(notificationsEnabled),
        .saveText: .bool(saveText), .saveImages: .bool(saveImages), .saveFiles: .bool(saveFiles),
        .historySize: .int(historySize), .sortOrder: .string(sortOrder.rawValue), .maxItemSizeMB: .int(maxItemSizeMB),
        .oversizeBehaviour: .string(oversizeBehaviour.rawValue), .expiryEnabled: .bool(expiryEnabled),
        .expiryDays: .int(expiryDays),
        .popupPosition: .string(popupPosition.rawValue), .popupScreen: .string(popupScreen.storageString),
        .pinPlacement: .string(pinPlacement.rawValue), .imageHeight: .int(imageHeight),
        .maxVisibleRows: .int(maxVisibleRows), .previewAutoOpen: .bool(previewAutoOpen),
        .previewDelayMs: .int(previewDelayMs), .highlightStyle: .string(highlightStyle.rawValue),
        .showSpecialSymbols: .bool(showSpecialSymbols), .showHexSwatch: .bool(showHexSwatch),
        .showAppIcons: .bool(showAppIcons), .showMenuBarIcon: .bool(showMenuBarIcon),
        .menuBarIconStyle: .string(menuBarIconStyle.rawValue), .showRecentCopy: .bool(showRecentCopy),
        .recentCopyLength: .int(recentCopyLength), .searchFieldVisibility: .string(searchFieldVisibility.rawValue),
        .showHeader: .bool(showHeader), .showFooter: .bool(showFooter),
        .popupFrame: .geometry(nil), .lastPopupOrigin: .geometry(nil),
        .ignoredApps: .strings(ignoredApps), .appFilterMode: .string(appFilterMode.rawValue),
        .ignoredTypes: .strings(ignoredTypes), .ignoreRemoteDevices: .bool(ignoreRemoteDevices),
        .ignoredRegexes: .strings(ignoredRegexes),
        .paused: .bool(paused), .clearOnQuit: .bool(clearOnQuit),
        .clearSystemClipboardOnClear: .bool(clearSystemClipboardOnClear),
        .confirmBeforeClearing: .bool(confirmBeforeClearing), .checkIntervalMs: .int(checkIntervalMs),
        .pasteboardExplainerShown: .bool(pasteboardExplainerShown),
    ]

    /// The range of each ranged key. `maxVisibleRows` also allows 0 (see ``clamp(_:for:)``).
    private static let ranges: [SettingsKey: ClosedRange<Int>] = [
        .historySize: historySizeRange, .maxItemSizeMB: maxItemSizeMBRange, .expiryDays: expiryDaysRange,
        .imageHeight: imageHeightRange, .maxVisibleRows: maxVisibleRowsRange, .previewDelayMs: previewDelayMsRange,
        .recentCopyLength: recentCopyLengthRange, .checkIntervalMs: checkIntervalMsRange,
    ]

    /// Clamps `value` into the key's range; keys without a range pass through.
    public static func clamp(_ value: Int, for key: SettingsKey) -> Int {
        guard let range = ranges[key] else { return value }
        if key == .maxVisibleRows, value <= 0 {
            return 0
        }
        return clamp(value, to: range)
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

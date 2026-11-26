import ClipSettings
import ClipShared

// MARK: Maximum item size (F-66)

public extension StorageSettingsModel {
    /// The largest copy that is saved, in MB, clamped to 1…500. Applies from the next copy.
    var maxItemSizeMB: Int {
        get { settings.maxItemSizeMB }
        set { settings.maxItemSizeMB = newValue }
    }

    var maxItemSizeRange: ClosedRange<Int> {
        SettingsDefaults.maxItemSizeMBRange
    }

    /// "Truncate" instead of "Skip" (I-14): a larger text copy is saved cut to the limit.
    var truncatesLargeText: Bool {
        get { settings.oversizeBehaviour == .truncate }
        set { settings.oversizeBehaviour = newValue ? .truncate : .skip }
    }
}

import ClipSettings
import CoreGraphics

/// The popup's size (F-49, F-50; architecture §8). Pure.
///
/// - The popup is resizable; the size it was last resized to is saved
///   (`SettingsStore.popupFrame`, by the controller at the end of a live resize) and
///   used when it opens again (F-49 AC1). Never smaller than three rows (AC2).
/// - "Maximum visible rows" N > 0 makes the content exactly N rows tall; the list
///   scrolls to the rest (F-50 AC3). 0 (unlimited, the default) uses the saved size,
///   whatever the item count (AC4). The width is always the saved one.
public enum PopupSizing {
    /// Which optional parts of the popup take height.
    public struct Chrome: Sendable, Equatable {
        public var showHeader: Bool
        public var showSearchField: Bool
        public var showFooter: Bool

        public init(showHeader: Bool, showSearchField: Bool, showFooter: Bool) {
            self.showHeader = showHeader
            self.showSearchField = showSearchField
            self.showFooter = showFooter
        }

        /// The chrome the settings ask for when the popup opens (with "During
        /// search" the field takes no height until you type, F-17 AC3).
        @MainActor
        public init(settings: SettingsStore) {
            self.init(
                showHeader: settings.showHeader,
                showSearchField: settings.searchFieldVisibility == .always,
                showFooter: settings.showFooter
            )
        }
    }

    /// The smallest size the popup can be resized to: three text rows tall (F-49 AC2).
    public static func minimumSize(chrome: Chrome) -> CGSize {
        CGSize(
            width: PopupLayout.minimumWidth,
            height: PopupLayout.minimumHeight(
                showHeader: chrome.showHeader,
                showSearchField: chrome.showSearchField,
                showFooter: chrome.showFooter
            )
        )
    }

    /// The size the popup opens at: the saved size (the 450 × 500 pt default before
    /// any resize), at least the minimum; with `maxVisibleRows` > 0 exactly that many
    /// rows tall.
    public static func openingSize(saved: CGSize?, maxVisibleRows: Int, chrome: Chrome) -> CGSize {
        let minimum = minimumSize(chrome: chrome)
        let base = saved ?? SettingsDefaults.popupSize
        let width = max(base.width, minimum.width)
        guard maxVisibleRows > 0 else {
            return CGSize(width: width, height: max(base.height, minimum.height))
        }
        let height = PopupLayout.height(
            forVisibleRows: maxVisibleRows,
            showHeader: chrome.showHeader,
            showSearchField: chrome.showSearchField,
            showFooter: chrome.showFooter
        )
        return CGSize(width: width, height: max(height, minimum.height))
    }
}

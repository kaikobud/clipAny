import ClipSettings
import ClipShared
import Observation

/// Settings › Appearance (requirements §5): "Highlight matches" (F-16) and "Show
/// search field" (F-17); the other Appearance settings arrive in later tasks.
@MainActor
@Observable
public final class AppearanceSettingsModel {
    @ObservationIgnored private let settings: SettingsStore

    public init(settings: SettingsStore) {
        self.settings = settings
    }

    /// "Highlight matches": Bold by default.
    public var highlightStyle: HighlightStyle {
        get { settings.highlightStyle }
        set { settings.highlightStyle = newValue }
    }

    /// "Show search field" (F-17): Always by default, or only during search.
    public var searchFieldVisibility: SearchFieldVisibility {
        get { settings.searchFieldVisibility }
        set { settings.searchFieldVisibility = newValue }
    }

    /// The "Show search field" menu's title for each choice.
    public static func title(of visibility: SearchFieldVisibility) -> String {
        switch visibility {
        case .always: String(localized: "Always", comment: "Settings › Appearance › Show search field: always shown (F-17).")
        case .duringSearch: String(
                localized: "During search",
                comment: "Settings › Appearance › Show search field: shown once you type (F-17)."
            )
        }
    }

    /// The menu's title for each style.
    public static func title(of style: HighlightStyle) -> String {
        switch style {
        case .bold: String(localized: "Bold", comment: "Settings › Appearance: a highlight style (F-16).")
        case .italic: String(localized: "Italic", comment: "Settings › Appearance: a highlight style (F-16).")
        case .underline: String(localized: "Underline", comment: "Settings › Appearance: a highlight style (F-16).")
        case .colour: String(
                localized: "Colour",
                comment: "Colour: the kind of a history item (VoiceOver) and a highlight style, a yellow background (F-16)."
            )
        }
    }
}

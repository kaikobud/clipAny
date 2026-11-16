import ClipSettings
import ClipShared
import Observation

/// Settings › Appearance (requirements §5). Its first control is "Highlight
/// matches" (F-16); the other Appearance settings arrive in later tasks.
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

import ClipSettings
import SwiftUI

/// Settings › Appearance (requirements §5): "Highlight matches" (F-16) and "Show
/// search field" (F-17).
struct AppearanceTab: View {
    @Bindable var model: AppearanceSettingsModel

    var body: some View {
        Form {
            Section(String(localized: "Search results", comment: "Settings › Appearance section title (F-16).")) {
                Picker(
                    String(localized: "Highlight matches", comment: "Settings: how matched characters are shown in search results (F-16)."),
                    selection: $model.highlightStyle
                ) {
                    ForEach(HighlightStyle.allCases, id: \.self) { style in
                        Text(AppearanceSettingsModel.title(of: style)).tag(style)
                    }
                }
                .accessibilityIdentifier("highlightStylePicker")
                Text(String(
                    localized: "Colour shows matches on a yellow background.",
                    comment: "Settings: explanation under Highlight matches (F-16 AC2)."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Section(String(localized: "Search field", comment: "Settings › Appearance section title (F-17).")) {
                Picker(
                    String(localized: "Show search field", comment: "Settings: when the popup shows its search field (F-17)."),
                    selection: $model.searchFieldVisibility
                ) {
                    ForEach(SearchFieldVisibility.allCases, id: \.self) { visibility in
                        Text(AppearanceSettingsModel.title(of: visibility)).tag(visibility)
                    }
                }
                .accessibilityIdentifier("searchFieldVisibilityPicker")
                Text(String(
                    localized: "During search hides the field until you start typing.",
                    comment: "Settings: explanation under Show search field (F-17 AC3)."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

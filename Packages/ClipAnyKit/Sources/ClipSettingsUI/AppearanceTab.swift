import ClipSettings
import SwiftUI

/// Settings › Appearance (requirements §5): "Highlight matches" (F-16).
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
        }
        .formStyle(.grouped)
    }
}

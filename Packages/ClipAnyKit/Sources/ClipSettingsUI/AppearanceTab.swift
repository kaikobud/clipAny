import ClipSettings
import ClipShared
import SwiftUI

/// Settings › Appearance (requirements §5): "Popup at" (F-11), "Screen" (F-12),
/// "Pinned items" (F-27), the menu bar (F-46–F-48), the list rows (F-06, F-32,
/// F-50–F-52), the preview (F-31), "Highlight matches" (F-16), "Show search
/// field" (F-17) and the header and footer (F-53).
struct AppearanceTab: View {
    @Bindable var model: AppearanceSettingsModel

    var body: some View {
        Form {
            Section(String(localized: "Position", comment: "Settings › Appearance section title (F-11, F-12).")) {
                Picker(
                    String(localized: "Popup at", comment: "Settings: where the popup opens (F-11)."),
                    selection: $model.popupPosition
                ) {
                    ForEach(PopupPositionSetting.allCases, id: \.self) { position in
                        Text(AppearanceSettingsModel.title(of: position)).tag(position)
                    }
                }
                .accessibilityIdentifier("popupPositionPicker")
                Picker(
                    String(localized: "Screen", comment: "Settings: the display the popup opens on (F-12)."),
                    selection: $model.popupScreen
                ) {
                    ForEach(model.screenOptions, id: \.self) { option in
                        Text(option.title).tag(option.choice)
                    }
                }
                .disabled(!model.usesScreenChoice)
                .accessibilityIdentifier("popupScreenPicker")
                Text(String(
                    localized: "Screen applies to Centre of the screen and Last position. The popup always stays on one screen.",
                    comment: "Settings: explanation under Screen (F-12)."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Section(String(localized: "Pins", comment: "Settings tab.")) {
                Picker(
                    String(localized: "Pinned items", comment: "Settings: where pinned items are listed in the popup (F-27)."),
                    selection: $model.pinPlacement
                ) {
                    ForEach(PinPlacement.allCases, id: \.self) { placement in
                        Text(AppearanceSettingsModel.title(of: placement)).tag(placement)
                    }
                }
                .accessibilityIdentifier("pinPlacementPicker")
            }
            Section(String(localized: "Menu bar", comment: "Settings › Appearance section title: the menu bar icon (F-46, F-47).")) {
                Toggle(
                    String(localized: "Show menu bar icon", comment: "Settings toggle: show the status item (F-46)."),
                    isOn: $model.showMenuBarIcon
                )
                .accessibilityIdentifier("showMenuBarIconToggle")
                Picker(
                    String(
                        localized: "Menu bar icon",
                        comment: "Settings › Appearance: the status item (Popup at, F-11; the icon style picker, F-47)."
                    ),
                    selection: $model.menuBarIconStyle
                ) {
                    ForEach(MenuBarIconStyle.allCases, id: \.self) { style in
                        Label {
                            Text(AppearanceSettingsModel.title(of: style))
                        } icon: {
                            if let image = AppearanceSettingsModel.image(of: style) {
                                Image(nsImage: image)
                            }
                        }
                        .tag(style)
                    }
                }
                .accessibilityIdentifier("menuBarIconStylePicker")
                Toggle(
                    String(
                        localized: "Show recent copy in menu bar",
                        comment: "Settings toggle: the current clipboard text is shown next to the menu bar icon (F-48)."
                    ),
                    isOn: $model.showRecentCopy
                )
                .accessibilityIdentifier("showRecentCopyToggle")
                Stepper(value: $model.recentCopyLength, in: AppearanceSettingsModel.recentCopyLengthRange) {
                    Text(String(
                        localized: "Up to \(model.recentCopyLength) characters",
                        comment: "Settings: how much of the recent copy the menu bar shows. The argument is a number (F-48)."
                    ))
                }
                .disabled(!model.showRecentCopy)
                .accessibilityIdentifier("recentCopyLengthStepper")
                Text(String(
                    localized: "With the icon hidden, the popup shortcut still works. Open the app again from Finder to show Settings.",
                    comment: "Settings: note under Show menu bar icon (F-46)."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Section(String(localized: "List", comment: "Settings › Appearance section title: how the popup's rows look (F-32, F-50).")) {
                Toggle(
                    String(
                        localized: "Show app icons",
                        comment: "Settings toggle: each row shows the icon of the app it was copied from (F-32)."
                    ),
                    isOn: $model.showAppIcons
                )
                .accessibilityIdentifier("showAppIconsToggle")
                Stepper(
                    value: $model.imageHeight,
                    in: AppearanceSettingsModel.imageHeightRange,
                    step: AppearanceSettingsModel.imageHeightStep
                ) {
                    Text(String(
                        localized: "Image height: \(model.imageHeight) pt",
                        comment: "Settings: the tallest image row in the popup. The argument is a number of points, 16 to 200 (F-51)."
                    ))
                }
                .accessibilityIdentifier("imageHeightStepper")
                Toggle(
                    String(
                        localized: "Show special symbols",
                        comment: "Settings toggle: rows show tabs, line breaks and leading or trailing spaces as symbols (F-52)."
                    ),
                    isOn: $model.showSpecialSymbols
                )
                .accessibilityIdentifier("showSpecialSymbolsToggle")
                Toggle(
                    String(
                        localized: "Show HEX colour swatch",
                        comment: "Settings toggle: a row whose text is a colour code like #FF8800 shows that colour (F-06)."
                    ),
                    isOn: $model.showHexSwatch
                )
                .accessibilityIdentifier("showHexSwatchToggle")
                Stepper(value: $model.maxVisibleRows, in: AppearanceSettingsModel.maxVisibleRowsRange) {
                    Text(model.maxVisibleRowsTitle)
                }
                .accessibilityIdentifier("maxVisibleRowsStepper")
                Text(String(
                    localized: "Unlimited uses the size you resize the popup to. Long items show one line; the preview shows all of it.",
                    comment: "Settings: explanation under Maximum visible rows (F-49, F-50)."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Section(String(
                localized: "Preview",
                comment: "Settings: the in-popup preview shortcut (General) and the preview section (Appearance, F-31)."
            )) {
                Toggle(
                    String(
                        localized: "Open the preview automatically",
                        comment: "Settings toggle: the preview opens by itself (F-31 AC3)."
                    ),
                    isOn: $model.previewAutoOpen
                )
                .accessibilityIdentifier("previewAutoOpenToggle")
                Stepper(
                    value: $model.previewDelayMs,
                    in: AppearanceSettingsModel.previewDelayRange,
                    step: AppearanceSettingsModel.previewDelayStep
                ) {
                    Text(String(
                        localized: "After \(model.previewDelayMs) ms",
                        comment: "Settings: the preview's auto-open delay. The argument is a number of milliseconds (F-31 AC3)."
                    ))
                }
                .disabled(!model.previewAutoOpen)
                .accessibilityIdentifier("previewDelayStepper")
                Text(String(
                    localized: "The preview opens once an item stays selected this long. ⌃Space opens and closes it.",
                    comment: "Settings: explanation under the preview delay (F-31)."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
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
            Section(String(
                localized: "Header and footer",
                comment: "Settings › Appearance section title: the popup's title and its row of buttons (F-53)."
            )) {
                Toggle(
                    String(localized: "Show title (header)", comment: "Settings toggle: the popup shows the app name at the top (F-53)."),
                    isOn: $model.showHeader
                )
                .accessibilityIdentifier("showHeaderToggle")
                Toggle(
                    String(
                        localized: "Show footer",
                        comment: "Settings toggle: the popup shows Clear, Settings, About and Quit at the bottom (F-53)."
                    ),
                    isOn: $model.showFooter
                )
                .accessibilityIdentifier("showFooterToggle")
                Text(String(
                    localized: "Hidden or not, the footer’s shortcuts work: ⌥⌘⌫ clears and ⌘, opens Settings.",
                    comment: "Settings: explanation under Show footer (F-53 AC1)."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }
}

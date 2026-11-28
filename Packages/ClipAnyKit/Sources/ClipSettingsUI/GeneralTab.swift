import ClipHotkeys
import ClipSettings
import SwiftUI

/// Settings › General, P0 controls (requirements §5).
struct GeneralTab: View {
    @Bindable var model: GeneralSettingsModel
    /// "Updates" (F-55); hidden without an updater.
    let updates: UpdateSettingsModel?

    var body: some View {
        Form {
            Section(String(localized: "Startup", comment: "Settings › General section title.")) {
                Toggle(String(localized: "Launch at login", comment: "Settings toggle (F-54)."), isOn: $model.launchAtLogin)
                    .accessibilityIdentifier("launchAtLoginToggle")
                loginItemNotes
            }
            if let updates {
                UpdatesSection(model: updates)
            }
            Section(String(localized: "Popup", comment: "Settings › General section title.")) {
                recorder(String(localized: "Open popup", comment: "Settings: the global popup shortcut."), .togglePopup)
                recorder(
                    String(
                        localized: "Paste previous item",
                        comment: "Settings: the global paste-previous shortcut, empty by default (F-10)."
                    ),
                    .pastePrevious
                )
                Toggle(
                    String(localized: "Cycle through history", comment: "Settings toggle: history cycling with the popup shortcut (F-09)."),
                    isOn: $model.historyCycling
                )
                .accessibilityIdentifier("historyCyclingToggle")
                Text(String(
                    localized: """
                    Keep the shortcut’s modifier keys held and press its key again to move down the list. \
                    Release them to pick the item.
                    """,
                    comment: "Settings: explanation under Cycle through history (F-09)."
                ))
                .font(.caption)
                .settingsNoteStyle()
                .fixedSize(horizontal: false, vertical: true)
            }
            Section(String(localized: "Search", comment: "Settings › General section title (F-15).")) {
                Picker(
                    String(localized: "Search mode", comment: "Settings: how typing in the popup filters the list (F-15)."),
                    selection: $model.searchMode
                ) {
                    ForEach(SearchModeSetting.allCases, id: \.self) { mode in
                        Text(GeneralSettingsModel.title(of: mode)).tag(mode)
                    }
                }
                .accessibilityIdentifier("searchModePicker")
                Text(String(
                    localized: """
                    Fuzzy finds the typed characters in order (“hlo” finds “hello”). Mixed tries exact, then fuzzy, \
                    then regular expression.
                    """,
                    comment: "Settings: explanation under Search mode (F-15)."
                ))
                .font(.caption)
                .settingsNoteStyle()
                .fixedSize(horizontal: false, vertical: true)
            }
            Section(String(localized: "Pasting", comment: "Settings › General section title.")) {
                Toggle(String(localized: "Paste automatically", comment: "Settings toggle (F-24)."), isOn: $model.autoPaste)
                    .accessibilityIdentifier("autoPasteToggle")
                Text(String(
                    localized: "↩ pastes into the app you were using and ⌥↩ only copies. Needs Accessibility access.",
                    comment: "Settings: explanation under Paste automatically."
                ))
                .font(.caption)
                .settingsNoteStyle()
                if model.showsAutoPasteExplanation {
                    Label {
                        Text(String(
                            localized: """
                            To paste for you, the app sends ⌘V to the app you were using, which needs Accessibility \
                            access. Allow it in the dialog or in System Settings › Privacy & Security › Accessibility. \
                            Until then, items are copied and you press ⌘V yourself.
                            """,
                            comment: "Settings: shown after turning on Paste automatically without Accessibility access (F-24 AC3)."
                        ))
                        .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "hand.raised.fill")
                            .accessibilityHidden(true)
                    }
                    .font(.caption)
                    .accessibilityIdentifier("autoPasteExplanation")
                }
                Toggle(
                    String(localized: "Always paste without formatting", comment: "Settings toggle (F-23)."),
                    isOn: $model.alwaysPastePlain
                )
                .accessibilityIdentifier("alwaysPlainToggle")
            }
            Section(String(localized: "Notifications", comment: "Settings › General section title (F-59).")) {
                Toggle(
                    String(
                        localized: "Notify on copy and select",
                        comment: "Settings toggle: a notification when a copy is recorded or an item is selected (F-59)."
                    ),
                    isOn: $model.notificationsEnabled
                )
                .accessibilityIdentifier("notificationsToggle")
                HStack {
                    Text(String(
                        localized: "Turning this on asks for permission. Sounds follow System Settings › Notifications.",
                        comment: "Settings: explanation under Notify on copy and select (F-59)."
                    ))
                    .font(.caption)
                    .settingsNoteStyle()
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(String(
                        localized: "Notification Settings…",
                        comment: "Settings button: opens System Settings › Notifications (F-59)."
                    )) {
                        model.openNotificationSettings()
                    }
                    .accessibilityIdentifier("openNotificationSettingsButton")
                }
            }
            Section(String(localized: "In the popup", comment: "Settings › General section title.")) {
                recorder(String(localized: "Delete item", comment: "Settings: the in-popup delete shortcut."), .deleteItem)
                recorder(String(localized: "Pin item", comment: "Settings: the in-popup pin shortcut."), .pinItem)
                recorder(String(localized: "Protect item", comment: "Settings: the in-popup protect shortcut (F-67)."), .protectItem)
                recorder(
                    String(
                        localized: "Preview",
                        comment: "Settings: the in-popup preview shortcut (General) and the preview section (Appearance, F-31)."
                    ),
                    .togglePreview
                )
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refresh() }
    }

    @ViewBuilder
    private var loginItemNotes: some View {
        if model.loginItemNeedsApproval {
            HStack {
                Text(String(localized: "Approve in System Settings", comment: "Settings: the login item waits for approval (ADR-0008)."))
                    .font(.caption)
                Spacer()
                Button(String(localized: "Open Login Items", comment: "Settings button: opens System Settings › Login Items.")) {
                    model.openLoginItems()
                }
                .accessibilityIdentifier("openLoginItemsButton")
            }
        } else if model.loginItemStatus == .notFound {
            Text(String(
                localized: "Launch at login is available when the app runs from the Applications folder.",
                comment: "Settings: the login item can't be found (e.g. a development build)."
            ))
            .font(.caption)
            .settingsNoteStyle()
        }
        if let error = model.loginItemError {
            SettingsWarning(message: error)
        }
    }

    private func recorder(_ title: String, _ name: HotkeyName) -> some View {
        ShortcutRecorderRow(
            title: title,
            name: name,
            warnings: name == .togglePopup ? model.popupShortcutWarnings : [],
            defaultHint: model.defaultHint(for: name),
            onChange: { model.shortcutDidChange(name, to: $0) }
        )
    }
}

/// Settings › General › Updates (F-55).
private struct UpdatesSection: View {
    @Bindable var model: UpdateSettingsModel

    var body: some View {
        Section(String(localized: "Updates", comment: "Settings › General section title (F-55).")) {
            HStack {
                Toggle(
                    String(localized: "Check for updates automatically", comment: "Settings toggle: Sparkle checks once a day (F-55)."),
                    isOn: $model.automaticallyChecksForUpdates
                )
                .accessibilityIdentifier("autoCheckUpdatesToggle")
                Spacer()
                Button(String(localized: "Check Now", comment: "Settings button: checks for a newer version now (F-55).")) {
                    model.checkNow()
                }
                .disabled(!model.canCheckForUpdates)
                .accessibilityIdentifier("checkForUpdatesButton")
            }
            Text(String(
                localized: """
                Checks once a day for a signed update over HTTPS. Nothing else is sent. When this is off, the app checks \
                only when you click Check Now.
                """,
                comment: "Settings: explanation under Check for updates automatically (F-55, NFR-08)."
            ))
            .font(.caption)
            .settingsNoteStyle()
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

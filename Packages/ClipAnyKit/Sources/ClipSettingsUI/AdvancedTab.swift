import SwiftUI

/// Settings › Advanced, P0 controls (requirements §5).
struct AdvancedTab: View {
    @Bindable var model: AdvancedSettingsModel

    var body: some View {
        Form {
            Section(String(localized: "Recording", comment: "Settings › Advanced section title.")) {
                Toggle(String(localized: "Pause recording", comment: "Settings toggle (F-41)."), isOn: $model.paused)
                    .accessibilityIdentifier("pauseToggle")
                Text(String(localized: "Same as ⌥-clicking the menu bar icon.", comment: "Settings: note under Pause recording."))
                    .font(.caption)
                    .settingsNoteStyle()
                LabeledContent(String(localized: "Clipboard check interval", comment: "Settings: polling interval in ms (F-01).")) {
                    HStack {
                        TextField(
                            String(localized: "Clipboard check interval", comment: "Settings: polling interval in ms (F-01)."),
                            value: $model.checkIntervalMs,
                            format: .number
                        )
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                        .accessibilityIdentifier("checkIntervalField")
                        Stepper(
                            String(localized: "Clipboard check interval", comment: "Settings: polling interval in ms (F-01)."),
                            value: $model.checkIntervalMs,
                            in: model.checkIntervalRange,
                            step: 100
                        )
                        .labelsHidden()
                        Text(String(localized: "ms", comment: "Unit: milliseconds."))
                            .settingsNoteStyle()
                    }
                }
            }
            Section(String(localized: "Clearing", comment: "Settings › Advanced section title.")) {
                Toggle(
                    String(localized: "Confirm before clearing", comment: "Settings toggle (F-43)."),
                    isOn: $model.confirmBeforeClearing
                )
                .accessibilityIdentifier("confirmClearToggle")
                Toggle(
                    String(
                        localized: "Clear history on quit",
                        comment: "Settings toggle: unpinned items are removed when the app quits (F-44)."
                    ),
                    isOn: $model.clearOnQuit
                )
                .accessibilityIdentifier("clearOnQuitToggle")
                Toggle(
                    String(
                        localized: "Clear system clipboard when clearing history",
                        comment: "Settings toggle: clearing the history also empties the clipboard (F-45)."
                    ),
                    isOn: $model.clearSystemClipboardOnClear
                )
                .accessibilityIdentifier("clearSystemClipboardToggle")
                Text(String(
                    localized: "Pinned and protected items are always kept when the history is cleared on quit.",
                    comment: "Settings: note under Clear history on quit (F-44)."
                ))
                .font(.caption)
                .settingsNoteStyle()
            }
            Section(String(localized: "Data", comment: "Settings › Advanced section title.")) {
                Button(role: .destructive) {
                    model.requestErase()
                } label: {
                    Text(Self.eraseTitle)
                }
                .disabled(model.isErasing)
                .accessibilityLabel(Self.eraseTitle)
                .accessibilityIdentifier("eraseAllDataButton")
                Text(String(
                    localized: "Securely deletes the history, pinned items included, and resets every setting. The app then restarts.",
                    comment: "Settings: note under Erase All Data (NFR-10)."
                ))
                .font(.caption)
                .settingsNoteStyle()
                if let failure = model.eraseFailure {
                    SettingsWarning(message: failure)
                        .accessibilityIdentifier("eraseFailureMessage")
                }
            }
            Section(String(localized: "About Secure Deletion", comment: "Settings › Advanced section title (F-65).")) {
                Text(String(
                    localized: """
                    The content of deleted, cleared and automatically removed items is overwritten in the app’s files. \
                    This is always on. SSDs, snapshots and backups may still hold older copies that no app can erase.
                    """,
                    comment: "Settings: what secure deletion does and can’t do (F-65)."
                ))
                .font(.caption)
                .settingsNoteStyle()
                .accessibilityIdentifier("secureDeletionNote")
            }
        }
        .formStyle(.grouped)
        .alert(
            String(localized: "Erase all data?", comment: "Confirmation title: Erase all data (NFR-10)."),
            isPresented: $model.isConfirmingErase
        ) {
            Button(String(localized: "Erase All Data", comment: "Confirmation button: erase all data (NFR-10)."), role: .destructive) {
                Task { await model.confirmErase() }
            }
            .accessibilityIdentifier("confirmEraseButton")
            Button(String(localized: "Cancel", comment: "Alert button."), role: .cancel) {
                model.cancelErase()
            }
            .accessibilityIdentifier("cancelEraseButton")
        } message: {
            Text(String(
                localized: "Your history, pinned items included, is securely deleted and all settings are reset. This can’t be undone.",
                comment: "Confirmation detail: Erase all data (NFR-10)."
            ))
        }
    }

    private static let eraseTitle = String(localized: "Erase All Data…", comment: "Settings button: erase all data (NFR-10).")
}

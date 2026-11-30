import AppKit
import ClipShared
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Storage (requirements §5): saved content types, history size, sort order, database size,
/// automatic deletion, and export and import (F-62).
struct StorageTab: View {
    @Bindable var model: StorageSettingsModel

    var body: some View {
        Form {
            Section(String(localized: "Saved content", comment: "Settings › Storage section title (F-07).")) {
                Toggle(String(localized: "Save text", comment: "Settings checkbox: store text copies (F-07)."), isOn: $model.saveText)
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("saveTextToggle")
                Toggle(String(localized: "Save images", comment: "Settings checkbox: store image copies (F-07)."), isOn: $model.saveImages)
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("saveImagesToggle")
                Toggle(String(localized: "Save files", comment: "Settings checkbox: store copied files (F-07)."), isOn: $model.saveFiles)
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("saveFilesToggle")
                Text(String(
                    localized: "Copies of an unchecked kind aren’t added to the history.",
                    comment: "Settings: note under the saved content checkboxes (F-07)."
                ))
                .font(.caption)
                .settingsNoteStyle()
            }
            Section(String(localized: "History", comment: "Settings › Storage section title.")) {
                LabeledContent(String(localized: "History size", comment: "Settings: the maximum number of unpinned items (F-35).")) {
                    HStack {
                        TextField(
                            String(localized: "History size", comment: "Settings: the maximum number of unpinned items (F-35)."),
                            value: $model.historySize,
                            format: .number
                        )
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                        .accessibilityIdentifier("historySizeField")
                        Stepper(
                            String(localized: "History size", comment: "Settings: the maximum number of unpinned items (F-35)."),
                            value: $model.historySize,
                            in: model.historySizeRange
                        )
                        .labelsHidden()
                        .accessibilityIdentifier("historySizeStepper")
                    }
                }
                Text(String(
                    localized: "Pinned and protected items don't count toward the limit.",
                    comment: "Settings: note under History size."
                ))
                .font(.caption)
                .settingsNoteStyle()
                Picker(
                    String(localized: "Sort by", comment: "Settings: the order of the history list (F-36)."),
                    selection: $model.sortOrder
                ) {
                    ForEach(ClipShared.SortOrder.allCases, id: \.self) { order in
                        Text(StorageSettingsModel.title(of: order)).tag(order)
                    }
                }
                .accessibilityIdentifier("sortOrderPicker")
                LabeledContent(String(localized: "Database size on disk", comment: "Settings: read-only label (F-35).")) {
                    Text(model.databaseSizeText ?? String(localized: "—", comment: "Settings: a value that isn't known yet."))
                        .monospacedDigit()
                        .settingsNoteStyle()
                        .accessibilityIdentifier("databaseSize")
                }
            }
            itemSizeSection
            expirySection
            transferSection
        }
        .formStyle(.grouped)
        .task { await model.refreshDatabaseSize() }
    }

    /// F-63.
    private var expirySection: some View {
        Section(String(localized: "Automatic deletion", comment: "Settings › Storage section title (F-63).")) {
            Toggle(
                String(localized: "Delete unpinned items older than", comment: "Settings toggle; a number of days follows (F-63)."),
                isOn: $model.expiryEnabled
            )
            .accessibilityIdentifier("expiryToggle")
            LabeledContent(String(localized: "Maximum age", comment: "Settings: the age after which items are deleted, in days (F-63).")) {
                HStack {
                    TextField(
                        String(localized: "Maximum age", comment: "Settings: the age after which items are deleted, in days (F-63)."),
                        value: $model.expiryDays,
                        format: .number
                    )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 70)
                    .accessibilityIdentifier("expiryDaysField")
                    Stepper(
                        String(localized: "Maximum age", comment: "Settings: the age after which items are deleted, in days (F-63)."),
                        value: $model.expiryDays,
                        in: model.expiryDaysRange
                    )
                    .labelsHidden()
                    .accessibilityIdentifier("expiryDaysStepper")
                    Text(String(localized: "days", comment: "Unit after a number of days (F-63)."))
                        .settingsNoteStyle()
                }
            }
            .disabled(!model.expiryEnabled)
            Text(String(
                localized: "Checked when the app starts and once an hour. Pinned and protected items are kept.",
                comment: "Settings: note under Delete unpinned items older than (F-63)."
            ))
            .font(.caption)
            .settingsNoteStyle()
        }
    }

    /// F-66: the maximum item size, and what happens to a larger copy.
    private var itemSizeSection: some View {
        Section(String(localized: "Large copies", comment: "Settings › Storage section title (F-66).")) {
            LabeledContent(String(localized: "Maximum item size", comment: "Settings: the largest copy that is saved, in MB (F-66).")) {
                HStack {
                    TextField(
                        String(localized: "Maximum item size", comment: "Settings: the largest copy that is saved, in MB (F-66)."),
                        value: $model.maxItemSizeMB,
                        format: .number
                    )
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 60)
                    .accessibilityIdentifier("maxItemSizeField")
                    Stepper(
                        String(localized: "Maximum item size", comment: "Settings: the largest copy that is saved, in MB (F-66)."),
                        value: $model.maxItemSizeMB,
                        in: model.maxItemSizeRange
                    )
                    .labelsHidden()
                    .accessibilityIdentifier("maxItemSizeStepper")
                    Text(String(localized: "MB", comment: "Settings: the unit after Maximum item size (megabytes)."))
                        .settingsNoteStyle()
                }
            }
            Toggle(
                String(
                    localized: "Save larger text copies cut to this size",
                    comment: "Settings: instead of skipping a too-large copy (F-66)."
                ),
                isOn: $model.truncatesLargeText
            )
            .accessibilityIdentifier("truncateLargeTextToggle")
            Text(String(
                localized: "A larger copy isn’t saved, and the popup says so. Images and files are never cut.",
                comment: "Settings: note under the maximum item size (F-66)."
            ))
            .font(.caption)
            .settingsNoteStyle()
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// F-62: the whole history to a JSON file, and back, through the save and open panels.
    private var transferSection: some View {
        Section(String(localized: "Export and import", comment: "Settings › Storage section title (F-62).")) {
            HStack {
                Button(
                    String(localized: "Export…", comment: "Settings › Storage: saves the history to a JSON file (F-62)."),
                    action: chooseExport
                )
                .accessibilityIdentifier("exportHistoryButton")
                Button(
                    String(localized: "Import…", comment: "Settings › Storage: adds the items of an exported JSON file (F-62)."),
                    action: chooseImport
                )
                .accessibilityIdentifier("importHistoryButton")
            }
            Text(String(
                localized: """
                An export holds your clipboard history unencrypted. clipAny never scrubs or deletes that file: \
                keep it safe, and delete it when you no longer need it.
                """,
                comment: "Settings › Storage: warning under Export… (F-62)."
            ))
            .font(.caption)
            .settingsNoteStyle()
            .fixedSize(horizontal: false, vertical: true)
            if let message = model.transferMessage {
                Text(message)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("transferMessage")
            }
        }
    }

    private func chooseExport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = String(
            localized: "clipAny History.json",
            comment: "Settings › Storage: the suggested name of an export file (F-62)."
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.exportHistory(to: url) }
    }

    private func chooseImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await model.importHistory(from: url) }
    }
}

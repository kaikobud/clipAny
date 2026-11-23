import ClipShared
import SwiftUI

/// Settings › Storage (requirements §5): saved content types, history size, sort order, database size.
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
                Text(String(localized: "Pinned items don't count toward the limit.", comment: "Settings: note under History size."))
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
        }
        .formStyle(.grouped)
        .task { await model.refreshDatabaseSize() }
    }
}

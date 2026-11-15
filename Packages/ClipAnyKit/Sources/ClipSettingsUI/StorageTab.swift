import SwiftUI

/// Settings › Storage, P0 controls (requirements §5).
struct StorageTab: View {
    @Bindable var model: StorageSettingsModel

    var body: some View {
        Form {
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
                    .foregroundStyle(.secondary)
                LabeledContent(String(localized: "Database size on disk", comment: "Settings: read-only label (F-35).")) {
                    Text(model.databaseSizeText ?? String(localized: "—", comment: "Settings: a value that isn't known yet."))
                        .monospacedDigit()
                        .accessibilityIdentifier("databaseSize")
                }
            }
        }
        .formStyle(.grouped)
        .task { await model.refreshDatabaseSize() }
    }
}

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
                    .foregroundStyle(.secondary)
                LabeledContent(String(localized: "Clipboard check interval", comment: "Settings: polling interval in ms (F-01).")) {
                    HStack {
                        TextField(
                            String(localized: "Clipboard check interval", comment: "Settings: polling interval in ms (F-01)."),
                            value: $model.checkIntervalMs,
                            format: .number
                        )
                        .labelsHidden()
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
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section(String(localized: "Clearing", comment: "Settings › Advanced section title.")) {
                Toggle(
                    String(localized: "Confirm before clearing", comment: "Settings toggle (F-43)."),
                    isOn: $model.confirmBeforeClearing
                )
                .accessibilityIdentifier("confirmClearToggle")
            }
        }
        .formStyle(.grouped)
    }
}

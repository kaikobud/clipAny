import ClipHotkeys
import KeyboardShortcuts
import SwiftUI

/// A labelled KeyboardShortcuts recorder with an optional default hint and warnings.
struct ShortcutRecorderRow: View {
    let title: String
    let name: HotkeyName
    let warnings: [String]
    let defaultHint: String?
    let onChange: (KeyboardShortcuts.Shortcut?) -> Void

    var body: some View {
        LabeledContent {
            VStack(alignment: .leading, spacing: 4) {
                KeyboardShortcuts.Recorder(for: name.keyboardShortcutsName, onChange: onChange)
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("shortcutRecorder.\(name.rawValue)")
                if let defaultHint {
                    Text(defaultHint)
                        .font(.caption)
                        .settingsNoteStyle()
                }
                ForEach(warnings, id: \.self) { warning in
                    SettingsWarning(message: warning, color: .orange)
                        .accessibilityIdentifier("shortcutWarning.\(name.rawValue)")
                }
            }
        } label: {
            Text(title)
        }
    }
}

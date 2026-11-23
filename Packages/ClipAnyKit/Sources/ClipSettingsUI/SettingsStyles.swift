import SwiftUI

extension View {
    /// Notes, hints and column titles in Settings: a little weaker than labels.
    /// SwiftUI's `.secondary` is below the 4.5:1 contrast the accessibility audit asks
    /// for at caption size in light mode (NFR-14).
    func settingsNoteStyle() -> some View {
        foregroundStyle(.primary.opacity(0.85))
    }
}

/// A warning or an error under a Settings control. Only the icon is coloured: orange or
/// red text at caption size has too little contrast (NFR-14).
struct SettingsWarning: View {
    let message: String
    var color: Color = .red

    var body: some View {
        Label {
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(color)
                .accessibilityHidden(true)
        }
        .font(.caption)
    }
}

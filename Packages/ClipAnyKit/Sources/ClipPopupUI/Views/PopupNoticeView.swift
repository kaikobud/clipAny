import SwiftUI

/// The popup's notice, above the footer. It takes no key focus and goes away with the
/// next key or click; only the lasting clipboard access notice (T-111) has a button,
/// "Open System Settings". Full label colour (NFR-14).
struct PopupNoticeView: View {
    let notice: PopupNotice
    @Environment(\.openURL) private var openURL

    /// System Settings › Privacy & Security; macOS documents no link to its pasteboard page.
    static let privacySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(notice.message)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("popupNotice")
                if notice.opensSystemSettings, let url = Self.privacySettingsURL {
                    Button(String(
                        localized: "Open System Settings",
                        comment: "Popup notice button: opens System Settings › Privacy & Security (T-111)."
                    )) {
                        openURL(url)
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("popupNoticeAction")
                }
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

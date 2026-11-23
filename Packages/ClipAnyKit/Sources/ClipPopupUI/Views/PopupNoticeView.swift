import SwiftUI

/// The popup's notice, above the footer. It takes no key focus and goes away with the
/// next key or click, so it has no button. Full label colour (NFR-14).
struct PopupNoticeView: View {
    let notice: PopupNotice

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(notice.message)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("popupNotice")
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

import SwiftUI

/// The popup's title bar area (F-53).
struct HeaderView: View {
    let title: String

    var body: some View {
        HStack {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: PopupLayout.headerHeight)
        .accessibilityIdentifier("popupHeader")
    }
}

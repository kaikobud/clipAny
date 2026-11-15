import SwiftUI

/// The popup's footer buttons: Clear, Settings, About and Quit (F-43, F-33, F-53).
struct FooterView: View {
    let productName: String
    let clear: () -> Void
    let openSettings: () -> Void
    let showAbout: () -> Void
    let quit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            button(
                String(localized: "Clear", comment: "Popup footer button: clears the unpinned history."),
                help: String(localized: "Clear unpinned history (⌥⌘⌫)", comment: "Tooltip of the popup's Clear button."),
                identifier: "footerClear",
                action: clear
            )
            Spacer()
            button(
                String(localized: "Settings…", comment: "Popup footer button: opens Settings."),
                help: String(localized: "Open Settings (⌘,)", comment: "Tooltip of the popup's Settings button."),
                identifier: "footerSettings",
                action: openSettings
            )
            button(
                String(localized: "About \(productName)", comment: "Popup footer button. The argument is the app name."),
                help: nil,
                identifier: "footerAbout",
                action: showAbout
            )
            button(
                String(localized: "Quit \(productName)", comment: "Menu bar menu item that quits the app. The argument is the app name."),
                help: nil,
                identifier: "footerQuit",
                action: quit
            )
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .frame(height: PopupLayout.footerHeight)
    }

    private func button(_ title: String, help: String?, identifier: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.borderless)
            .help(help ?? title)
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier)
    }
}

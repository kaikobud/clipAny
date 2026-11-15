import SwiftUI

/// What a footer control does (F-43, F-33, F-53). Each one goes through
/// ``PopupViewModel/perform(_:)``, the same path as its keyboard shortcut.
public enum PopupFooterAction: CaseIterable, Sendable {
    /// "Clear": the unpinned history, like ⌥⌘⌫.
    case clear
    /// "Clear All": everything including pins, like ⇧⌥⌘⌫.
    case clearAll
    case openSettings
    case showAbout
    case quit
}

/// The popup's footer: Clear (with Clear All in its menu), Settings, About and Quit
/// (F-43, F-33, F-53).
struct FooterView: View {
    let productName: String
    let perform: (PopupFooterAction) -> Void

    var body: some View {
        HStack(spacing: 12) {
            clearMenu
            Spacer()
            button(
                String(localized: "Settings…", comment: "Popup footer button: opens Settings."),
                help: String(localized: "Open Settings (⌘,)", comment: "Tooltip of the popup's Settings button."),
                identifier: "footerSettings",
                action: .openSettings
            )
            button(
                String(localized: "About \(productName)", comment: "Popup footer button. The argument is the app name."),
                help: nil,
                identifier: "footerAbout",
                action: .showAbout
            )
            button(
                String(localized: "Quit \(productName)", comment: "Menu bar menu item that quits the app. The argument is the app name."),
                help: nil,
                identifier: "footerQuit",
                action: .quit
            )
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .frame(height: PopupLayout.footerHeight)
    }

    /// A click clears the unpinned history; the menu offers Clear All. One control
    /// keeps the footer within the popup's minimum width.
    private var clearMenu: some View {
        let title = String(localized: "Clear", comment: "Popup footer button: clears the unpinned history.")
        let clearAll = String(localized: "Clear All", comment: "Popup footer menu item: clears the whole history, pins included.")
        return Menu {
            Button(clearAll) { perform(.clearAll) }
                .help(String(localized: "Clear the whole history, pins included (⇧⌥⌘⌫)", comment: "Tooltip of the popup's Clear All item."))
                .accessibilityLabel(clearAll)
                .accessibilityIdentifier("footerClearAll")
        } label: {
            Text(title)
        } primaryAction: {
            perform(.clear)
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .menuIndicator(.visible)
        .fixedSize()
        .help(String(localized: "Clear unpinned history (⌥⌘⌫)", comment: "Tooltip of the popup's Clear button."))
        .accessibilityLabel(title)
        .accessibilityIdentifier("footerClear")
    }

    private func button(_ title: String, help: String?, identifier: String, action: PopupFooterAction) -> some View {
        Button(title) { perform(action) }
            .buttonStyle(.borderless)
            .help(help ?? title)
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier)
    }
}

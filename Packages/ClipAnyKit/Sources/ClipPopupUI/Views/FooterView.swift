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

/// The popup's footer: Clear (with Clear All in the menu beside it), Settings, About and Quit
/// (F-43, F-33, F-53).
struct FooterView: View {
    let productName: String
    let perform: (PopupFooterAction) -> Void

    var body: some View {
        controls
            .frame(height: PopupLayout.footerHeight)
    }

    /// The footer without its fixed height, which would hide a wrapped label from a test.
    var controls: some View {
        HStack(spacing: 12) {
            clearControls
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
    }

    /// A click clears the unpinned history; the small menu beside it offers Clear All,
    /// which keeps the footer within the popup's minimum width. Two controls, each
    /// with its own VoiceOver label and action (NFR-14): one `Menu` with a primary
    /// action exposes an unlabelled menu part and no press action.
    private var clearControls: some View {
        let clearAll = String(localized: "Clear All", comment: "Popup footer menu item: clears the whole history, pins included.")
        return HStack(spacing: 2) {
            button(
                String(localized: "Clear", comment: "Popup footer button: clears the unpinned history."),
                help: String(localized: "Clear unpinned history (⌥⌘⌫)", comment: "Tooltip of the popup's Clear button."),
                identifier: "footerClear",
                action: .clear
            )
            Menu {
                Button(clearAll) { perform(.clearAll) }
                    .help(String(
                        localized: "Clear the whole history, pins included (⇧⌥⌘⌫)",
                        comment: "Tooltip of the popup's Clear All item."
                    ))
                    .accessibilityLabel(clearAll)
                    .accessibilityIdentifier("footerClearAll")
            } label: {
                Label(moreClearing, systemImage: "chevron.down")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(moreClearing)
            .help(moreClearing)
            .accessibilityIdentifier("footerClearMenu")
        }
    }

    private var moreClearing: String {
        String(localized: "More ways to clear", comment: "Popup footer: VoiceOver label and tooltip of the menu that offers Clear All.")
    }

    private func button(_ title: String, help: String?, identifier: String, action: PopupFooterAction) -> some View {
        Button { perform(action) } label: {
            // Labels are cut in a narrow popup, never wrapped (F-56). The limit must be on
            // the text itself: one around the buttons has no effect on them.
            Text(title).lineLimit(1).truncationMode(.tail)
        }
        .buttonStyle(.borderless)
        .help(help ?? title)
        // Tab reaches the footer whatever "Keyboard navigation" is set to (NFR-14):
        // About and Quit have no shortcut of their own in the popup.
        .focusable(interactions: .edit)
        .onKeyPress(keys: [.space, .return]) { _ in
            perform(action)
            return .handled
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }
}

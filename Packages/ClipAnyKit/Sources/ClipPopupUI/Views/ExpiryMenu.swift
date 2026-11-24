import AppKit
import SwiftUI

/// The preview's "Expire after…" menu (F-63). An AppKit pull-down button: unlike SwiftUI's
/// menus it offers VoiceOver every action the accessibility audit asks for (NFR-14).
struct ExpiryMenu: NSViewRepresentable {
    let model: PreviewModel

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = FirstMousePopUpButton(frame: .zero, pullsDown: true)
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        button.setAccessibilityIdentifier("previewExpiryMenu")
        button.setAccessibilityHelp(String(
            localized: "Removes this item after the chosen time.",
            comment: "VoiceOver hint of the preview's Expire after… menu (F-63)."
        ))
        // A pull-down button shows its first item as the title.
        button.addItem(withTitle: String(
            localized: "Expire after…",
            comment: "Preview menu: the item is removed after the chosen time (F-63)."
        ))
        for choice in ExpiryChoice.allCases {
            let item = NSMenuItem(title: choice.title, action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
            item.target = context.coordinator
            item.representedObject = choice
            button.menu?.addItem(item)
        }
        return button
    }

    func updateNSView(_: NSPopUpButton, context: Context) {
        context.coordinator.model = model
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    @MainActor
    final class Coordinator: NSObject {
        var model: PreviewModel

        init(model: PreviewModel) {
            self.model = model
        }

        @objc func choose(_ item: NSMenuItem) {
            guard let choice = item.representedObject as? ExpiryChoice else { return }
            Task { await model.expire(after: choice) }
        }
    }
}

/// The preview never becomes key (EC-16), so a click must work in a window that isn't.
private final class FirstMousePopUpButton: NSPopUpButton {
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }
}

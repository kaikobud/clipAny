import AppKit
import SwiftUI

/// Gives the panel access to the search field (ADR-0006): focus, and whether the
/// field editor holds uncommitted IME text (EC-21), which the key matcher must not take.
@MainActor
public final class SearchFieldController {
    weak var field: NSSearchField?

    public init() {}

    /// The field editor has marked (uncommitted) text.
    public var hasMarkedText: Bool {
        guard let editor = field?.currentEditor() as? NSTextView else { return false }
        return editor.hasMarkedText()
    }

    /// Makes the search field the first responder of its window.
    public func focus() {
        guard let field, let window = field.window else { return }
        if window.firstResponder !== field.currentEditor() {
            window.makeFirstResponder(field)
        }
    }

    /// The field editor's text, as a key press would leave it.
    public var stringValue: String {
        field?.stringValue ?? ""
    }
}

/// `NSSearchField` in SwiftUI (ADR-0006): a SwiftUI `TextField` exposes neither
/// marked text nor reliable first-responder control on macOS 14.
struct SearchFieldView: NSViewRepresentable {
    @Binding var text: String
    let controller: SearchFieldController

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = String(localized: "Type to search", comment: "Placeholder of the popup's search field.")
        field.setAccessibilityLabel(String(localized: "Search clipboard history", comment: "VoiceOver label of the popup's search field."))
        field.setAccessibilityIdentifier("popupSearchField")
        field.sendsSearchStringImmediately = true
        field.focusRingType = .none
        field.delegate = context.coordinator
        field.stringValue = text
        controller.field = field
        return field
    }

    func updateNSView(_ field: NSSearchField, context _: Context) {
        controller.field = field
        if field.stringValue != text, !controller.hasMarkedText {
            field.stringValue = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, controller: controller)
    }

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        private let text: Binding<String>
        private let controller: SearchFieldController

        init(text: Binding<String>, controller: SearchFieldController) {
            self.text = text
            self.controller = controller
        }

        /// Searches committed text only: IME composition doesn't change the query (EC-21).
        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField, !controller.hasMarkedText else { return }
            if text.wrappedValue != field.stringValue {
                text.wrappedValue = field.stringValue
            }
        }
    }
}

import AppKit
import SwiftUI

/// Renders a Settings view off screen (never shown) and inspects its AppKit text
/// fields (T-118, T-119). The accessibility identifiers live on SwiftUI's accessibility
/// elements, not on these AppKit views, so fields are found by type.
@MainActor
enum FormFieldInspection {
    /// Every editable text field of `view`, laid out at the Settings width.
    static func editableTextFields(in view: some View, height: CGFloat = 1200) -> [NSTextField] {
        let frame = NSRect(x: 0, y: 0, width: 520, height: height)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: true)
        let host = NSHostingView(rootView: view)
        host.frame = window.contentLayoutRect
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        return textFields(in: host).filter(\.isEditable)
    }

    /// A `.roundedBorder` text field in a grouped form, rendered the same way. SwiftUI
    /// draws the box differently outside a form.
    static func roundedBorderReference() -> NSTextField? {
        let reference = Form {
            TextField("Reference", text: .constant(""), prompt: Text("Reference"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
        }
        .formStyle(.grouped)
        return editableTextFields(in: reference, height: 200).first { $0.isBezeled }
    }

    /// Whether `field` shows the same box as `reference`.
    static func showsBox(_ field: NSTextField, like reference: NSTextField) -> Bool {
        field.isBezeled && field.drawsBackground && field.bezelStyle == reference.bezelStyle
    }

    private static func textFields(in view: NSView) -> [NSTextField] {
        let own = (view as? NSTextField).map { [$0] } ?? []
        return own + view.subviews.flatMap(textFields(in:))
    }
}

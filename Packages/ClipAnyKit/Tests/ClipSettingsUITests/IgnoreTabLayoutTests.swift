import AppKit
import SwiftUI
import Testing
@testable import ClipSettingsUI

/// T-118 (Stage 4 gap D-2): the Ignore tab's entry fields show a box with their hint
/// inside, so people can see where to type. In the grouped form a plain text field
/// was only a label beside a borderless typing area.
@MainActor
struct IgnoreTabLayoutTests {
    private let settings = TestSettings()

    /// The tab's two editable fields (a new pasteboard type, a new regular expression).
    @Test func testEntryFieldsShowABox() throws {
        let hosted = HostedIgnoreTab(model: IgnoreSettingsModel(settings: settings.store))
        let fields = hosted.editableTextFields
        // The box of a rounded text field as SwiftUI draws it in a grouped form.
        let reference = try #require(Self.roundedBorderReference())

        #expect(fields.count == 2)
        for field in fields {
            let name = field.placeholderString ?? "a field without a hint"
            #expect(field.isBezeled && field.drawsBackground, "\(name) has no visible box")
            #expect(field.bezelStyle == reference.bezelStyle, "\(name) isn't a rounded box like the other Settings fields")
            #expect(field.frame.width >= 160, "\(name) is \(field.frame.width) pt wide")
        }
        #expect(Set(fields.compactMap(\.placeholderString)) == ["Type identifier", "Regular expression"])
    }

    /// A `.roundedBorder` text field in a grouped form, hosted the same way (SwiftUI
    /// draws the box differently outside a form).
    private static func roundedBorderReference() -> NSTextField? {
        let reference = Form {
            TextField("Reference", text: .constant(""), prompt: Text("Reference"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
        }
        .formStyle(.grouped)
        let host = NSHostingView(rootView: reference)
        host.frame = NSRect(x: 0, y: 0, width: 520, height: 200)
        host.layoutSubtreeIfNeeded()
        func fields(in view: NSView) -> [NSTextField] {
            let own = (view as? NSTextField).map { [$0] } ?? []
            return own + view.subviews.flatMap(fields(in:))
        }
        return fields(in: host).first { $0.isEditable && $0.isBezeled }
    }
}

/// `IgnoreTab` in an off-screen window (never shown), laid out at the Settings width.
@MainActor
private final class HostedIgnoreTab {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 1200), styleMask: [.titled], backing: .buffered, defer: true)
    let host: NSHostingView<IgnoreTab>

    init(model: IgnoreSettingsModel) {
        host = NSHostingView(rootView: IgnoreTab(model: model))
        host.frame = window.contentLayoutRect
        window.contentView = host
        host.layoutSubtreeIfNeeded()
    }

    /// Every editable text field in the tab. The accessibility identifiers live on
    /// SwiftUI's accessibility elements, not on these AppKit views.
    var editableTextFields: [NSTextField] {
        func fields(in view: NSView) -> [NSTextField] {
            let own = (view as? NSTextField).map { [$0] } ?? []
            return own + view.subviews.flatMap(fields(in:))
        }
        return fields(in: host).filter(\.isEditable)
    }
}

import AppKit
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
        let fields = FormFieldInspection.editableTextFields(in: IgnoreTab(model: IgnoreSettingsModel(settings: settings.store)))
        // The box of a rounded text field as SwiftUI draws it in a grouped form.
        let reference = try #require(FormFieldInspection.roundedBorderReference())

        #expect(fields.count == 2)
        for field in fields {
            let name = field.placeholderString ?? "a field without a hint"
            #expect(FormFieldInspection.showsBox(field, like: reference), "\(name) has no visible box like the other Settings fields")
            #expect(field.frame.width >= 160, "\(name) is \(field.frame.width) pt wide")
        }
        #expect(Set(fields.compactMap(\.placeholderString)) == ["Type identifier", "Regular expression"])
    }
}

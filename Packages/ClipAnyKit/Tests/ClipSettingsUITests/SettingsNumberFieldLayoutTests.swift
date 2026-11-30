import AppKit
import ClipTestSupport
import Testing
@testable import ClipSettingsUI

/// T-119 (Stage 4 gap D-3): the number fields in Storage (History size, Maximum age,
/// Maximum item size) and Advanced (Clipboard check interval) show a box, as every
/// text field in Settings does since T-118.
@MainActor
struct SettingsNumberFieldLayoutTests {
    private let settings = TestSettings()

    @Test func testNumberFieldsShowABox() throws {
        let maintenance = SpyMaintenance()
        let storage = FormFieldInspection.editableTextFields(
            in: StorageTab(model: StorageSettingsModel(settings: settings.store, maintenance: maintenance, clock: ManualClock()))
        )
        let advanced = FormFieldInspection.editableTextFields(
            in: AdvancedTab(model: AdvancedSettingsModel(settings: settings.store, maintenance: maintenance))
        )
        let reference = try #require(FormFieldInspection.roundedBorderReference())

        #expect(storage.count == 3)
        #expect(advanced.count == 1)
        for (index, field) in (storage + advanced).enumerated() {
            let name = "number field \(index + 1) (value \(field.stringValue))"
            #expect(FormFieldInspection.showsBox(field, like: reference), "\(name) has no visible box")
        }
    }
}

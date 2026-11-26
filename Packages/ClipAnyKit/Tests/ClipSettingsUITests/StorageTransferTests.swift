import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipSettingsUI

/// Settings › Storage › Export and import (F-62): the chosen file goes to the app's
/// maintenance actions, and the tab says what happened.
@MainActor
struct StorageTransferTests {
    private let settings = TestSettings()
    private let maintenance = SpyMaintenance()

    private struct Failure: LocalizedError {
        var errorDescription: String? {
            "The disk is full."
        }
    }

    @Test func testExportAndImportReportTheResult() async {
        let model = StorageSettingsModel(settings: settings.store, maintenance: maintenance, clock: ManualClock())
        let file = URL(fileURLWithPath: "/private/tmp/clipAny History.json")
        await model.exportHistory(to: file)
        #expect(maintenance.exports == [file])
        #expect(model.transferMessage == "Exported to “clipAny History.json”.")

        maintenance.importSummary = HistoryImportSummary(imported: 11, skipped: 1)
        await model.importHistory(from: file)
        #expect(maintenance.imports == [file])
        #expect(model.transferMessage == "Imported. New items: 11. Already there: 1.")

        maintenance.transferError = Failure()
        await model.exportHistory(to: file)
        #expect(model.transferMessage == "The export failed: The disk is full.")
        await model.importHistory(from: file)
        #expect(model.transferMessage == "Nothing was imported. The disk is full.")
    }
}

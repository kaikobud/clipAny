import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// Export and import through Settings' maintenance (F-62), over the real composition root.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryTransferTests {
    /// AC1, AC2: an export written by one app is imported by another: the items appear
    /// in the popup and are found by search right away; the file is owner-only (0600).
    @Test func testExportThenImportIntoAnotherApp() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clipany-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("export.json")

        let source = EnvironmentHarness()
        await source.start()
        await source.copy("Quarterly report")
        await source.copy("Invoice 2024")
        await source.waitUntil { source.titles.count == 2 }
        try await source.environment.maintenance.exportHistory(to: file)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)

        let target = EnvironmentHarness()
        await target.start()
        let summary = try await target.environment.maintenance.importHistory(from: file)
        #expect(summary == HistoryImportSummary(imported: 2, skipped: 0))
        await target.waitUntil { target.titles.count == 2 }
        #expect(target.titles == ["Invoice 2024", "Quarterly report"])
        await target.openPopup()
        target.environment.viewModel.query = "quarterly"
        await target.waitUntil { target.titles == ["Quarterly report"] }
        #expect(target.titles == ["Quarterly report"], "the search index has the imported items")
    }
}

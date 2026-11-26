import ClipHistory
import ClipSettingsUI
import ClipShared
import Foundation
import os

/// Settings' store work (F-35, F-62, NFR-10), over the history store once it is open. Until then
/// (the store opens after the status item, NFR-19) requests are skipped: retention
/// also runs with every record, so nothing is lost.
@MainActor
final class SettingsMaintenance: SettingsMaintenanceActions {
    private var store: (any HistoryReading & HistoryEditing & HistoryTransferring)?
    /// After an import: the search index is built again (the list follows the store by itself).
    private var onImported: (@MainActor () async -> Void)?
    /// Runs Erase all data (`EraseAllDataService`, set by the composition root).
    var onEraseAllData: (@MainActor () async throws -> Void)?
    private let logger = Log.logger(.settings)

    func attach(_ store: any HistoryReading & HistoryEditing & HistoryTransferring, onImported: (@MainActor () async -> Void)? = nil) {
        self.store = store
        self.onImported = onImported
    }

    func applyRetention(_ policy: RetentionPolicy) async {
        guard let store else { return }
        do {
            let evicted = try await store.applyRetention(policy)
            logger.info("retention removed \(evicted.count, privacy: .public) items")
        } catch {
            logger.error("retention failed: \(String(describing: error), privacy: .public)")
        }
    }

    func databaseSizeBytes() async -> Int64? {
        guard let store else { return nil }
        return try? await store.databaseSizeBytes()
    }

    /// F-62 AC1: the whole history to `url`, mode 0600.
    func exportHistory(to url: URL) async throws {
        guard let store else { throw HistoryUnavailable() }
        let data = try await store.exportData()
        try HistoryStore.writeExport(data, to: url)
        logger.info("history exported: \(data.count, privacy: .public) bytes")
    }

    /// F-62 AC2, AC3: all or nothing; the search index follows.
    func importHistory(from url: URL) async throws -> HistoryImportSummary {
        guard let store else { throw HistoryUnavailable() }
        let summary = try await store.importData(Data(contentsOf: url))
        logger.info("history imported: \(summary.imported, privacy: .public) new, \(summary.skipped, privacy: .public) skipped")
        await onImported?()
        return summary
    }

    /// NFR-10. Throws `EraseError` (a `LocalizedError`) when nothing could be erased.
    func eraseAllData() async throws {
        try await onEraseAllData?()
    }
}

/// The store isn't open yet (it opens after the status item, NFR-19).
struct HistoryUnavailable: LocalizedError {
    var errorDescription: String? {
        String(
            localized: "The history isn’t open yet. Try again in a moment.",
            comment: "Settings › Storage: export or import before the history has opened (F-62)."
        )
    }
}

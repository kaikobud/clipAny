import ClipSettingsUI
import ClipShared
import os

/// Settings' store work (F-35, NFR-10), over the history store once it is open. Until then
/// (the store opens after the status item, NFR-19) requests are skipped: retention
/// also runs with every record, so nothing is lost.
@MainActor
final class SettingsMaintenance: SettingsMaintenanceActions {
    private var store: (any HistoryReading & HistoryEditing)?
    /// Runs Erase all data (`EraseAllDataService`, set by the composition root).
    var onEraseAllData: (@MainActor () async throws -> Void)?
    private let logger = Log.logger(.settings)

    func attach(_ store: any HistoryReading & HistoryEditing) {
        self.store = store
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

    /// NFR-10. Throws `EraseError` (a `LocalizedError`) when nothing could be erased.
    func eraseAllData() async throws {
        try await onEraseAllData?()
    }
}

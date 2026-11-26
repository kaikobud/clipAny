import ClipShared
import Foundation

/// The store work Settings asks the app to do (architecture §3.2). The composition
/// root implements it over the history store; Settings never touches persistence.
@MainActor
public protocol SettingsMaintenanceActions: AnyObject {
    /// Evicts down to a lowered history size (F-35 AC2).
    func applyRetention(_ policy: RetentionPolicy) async
    /// The database's size on disk; `nil` while the store isn't open.
    func databaseSizeBytes() async -> Int64?
    /// Erase all data (NFR-10): scrubs the history, removes the preferences and
    /// relaunches the app. Throws a `LocalizedError` when the data couldn't be erased.
    func eraseAllData() async throws
    /// F-62 AC1: writes the whole history to `url` as a JSON export (mode 0600).
    func exportHistory(to url: URL) async throws
    /// F-62 AC2, AC3: imports an export; a file that fails its check changes nothing.
    func importHistory(from url: URL) async throws -> HistoryImportSummary
}

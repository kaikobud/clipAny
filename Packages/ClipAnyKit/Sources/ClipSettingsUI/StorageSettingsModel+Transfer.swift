import ClipShared
import Foundation

// MARK: Export and import (F-62)

public extension StorageSettingsModel {
    /// Writes the whole history to `url` (chosen in a save panel) and says how it went.
    func exportHistory(to url: URL) async {
        guard let maintenance else { return }
        do {
            try await maintenance.exportHistory(to: url)
            transferMessage = String(
                localized: "Exported to “\(url.lastPathComponent)”.",
                comment: "Settings › Storage: the export was written (F-62). The argument is the file's name."
            )
        } catch {
            transferMessage = String(
                localized: "The export failed: \(error.localizedDescription)",
                comment: "Settings › Storage: the export couldn't be written (F-62). The argument is the reason."
            )
        }
    }

    /// Imports the export at `url` (chosen in an open panel): all or nothing (AC3).
    func importHistory(from url: URL) async {
        guard let maintenance else { return }
        do {
            let summary = try await maintenance.importHistory(from: url)
            transferMessage = String(
                localized: "Imported. New items: \(summary.imported). Already there: \(summary.skipped).",
                comment: "Settings › Storage: an import finished (F-62). The arguments are counts of items."
            )
            await refreshDatabaseSize()
        } catch {
            transferMessage = String(
                localized: "Nothing was imported. \(error.localizedDescription)",
                comment: "Settings › Storage: an import failed and changed nothing (F-62 AC3). The argument is the reason."
            )
        }
    }
}

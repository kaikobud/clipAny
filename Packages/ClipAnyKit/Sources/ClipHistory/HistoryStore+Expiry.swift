import ClipShared
import Foundation
import GRDB

/// Expiry (F-63): per-item times to live and the global age limit. Both delete through
/// the scrubbing path (I-11, F-65).
public extension HistoryStore {
    /// The item is removed at `date`; `nil` = never by its own time to live.
    func setExpiry(_ date: Date?, for id: ItemID) async throws {
        try await updateItem(id, sql: "UPDATE item SET expiresAt = ? WHERE id = ?", [date?.timeIntervalSince1970, id.rawValue])
    }

    /// Removes every item whose time to live has ended by `now` (pins too: it was set on
    /// that item) and, with a `cutoff`, the history items last copied before it. Pins,
    /// protected items and snippets are spared by the age limit. Returns the removed ids.
    func removeExpired(at now: Date, lastCopiedBefore cutoff: Date?) async throws -> [ItemID] {
        let deletion = try await writer.write { database in
            var ids = try Int64.fetchSet(
                database,
                sql: "SELECT id FROM item WHERE expiresAt <= ?",
                arguments: [now.timeIntervalSince1970]
            )
            if let cutoff {
                try ids.formUnion(Int64.fetchSet(
                    database,
                    sql: "SELECT id FROM item WHERE \(Eviction.candidates) AND lastCopiedAt < ?",
                    arguments: [cutoff.timeIntervalSince1970]
                ))
            }
            return try ItemDeletion.delete(ids.sorted(), in: database)
        }
        await didRemoveContent(blobNames: deletion.blobNames, removedItems: !deletion.ids.isEmpty)
        return deletion.ids
    }

    /// When the next item's time to live ends; `nil` if no item has one.
    func nextExpiry() async throws -> Date? {
        try await writer.read { database in
            try Double.fetchOne(database, sql: "SELECT MIN(expiresAt) FROM item WHERE expiresAt IS NOT NULL")
        }.map(Date.init(timeIntervalSince1970:))
    }
}

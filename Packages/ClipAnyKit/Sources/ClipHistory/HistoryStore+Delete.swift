import ClipShared
import GRDB

/// Delete, clear and forget share one path (F-25, F-43, F-42, F-65, NFR-13):
/// collect the blob names and delete the rows (representations cascade, and
/// secure_delete zeroes the pages) in one transaction; after commit, scrub the
/// blobs and schedule the debounced `wal_checkpoint(TRUNCATE)`.
public extension HistoryStore {
    /// Scrubbing delete. Unknown ids are ignored.
    func delete(_ ids: [ItemID]) async throws {
        try await removeItems(ids.map(\.rawValue))
    }

    /// F-43: `.unpinned` keeps pins (F-30 AC1), protected items (F-67 AC2) and snippets;
    /// `.all` removes everything but snippets (F-64 AC1) and then sweeps any orphan blob.
    /// Returns the number of items removed.
    func clear(_ scope: ClearScope) async throws -> Int {
        let deletion = try await writer.write { database in
            let sql = switch scope {
            case .unpinned: "SELECT id FROM item WHERE \(Eviction.candidates)"
            case .all: "SELECT id FROM item WHERE collection = 'history'"
            }
            return try ItemDeletion.delete(Int64.fetchAll(database, sql: sql), in: database)
        }
        await didRemoveContent(blobNames: deletion.blobNames, removedItems: !deletion.ids.isEmpty)
        if scope == .all {
            try await sweepOrphanBlobs()
        }
        return deletion.ids.count
    }
}

import ClipShared
import GRDB

/// Size-limit eviction (architecture §4.4, F-35, F-36 AC2, EC-28, I-03).
///
/// Candidates are unpinned, unprotected history items, never the item just recorded.
/// When there are more candidates than the limit, the surplus goes from the end of the
/// active sort. Pins, protected items (F-67) and snippets (F-64) never count toward the
/// limit and are never evicted.
enum Eviction {
    /// Deletes the surplus inside the caller's transaction and returns the doomed
    /// items and their blob names (to scrub after commit).
    static func evict(
        in database: Database,
        policy: RetentionPolicy,
        sparing spared: Int64?
    ) throws -> ItemDeletion {
        let limit = max(policy.historyLimit, 0)
        let count = try Int.fetchOne(database, sql: candidateCountSQL) ?? 0
        let surplus = count - limit
        guard surplus > 0 else { return ItemDeletion() }
        let ids = try Int64.fetchAll(
            database,
            sql: """
            SELECT id FROM item
            WHERE \(candidates) AND id IS NOT ?
            ORDER BY \(evictionOrder(policy.sort))
            LIMIT ?
            """,
            arguments: [spared, surplus]
        )
        return try ItemDeletion.delete(ids, in: database)
    }

    /// Also what "Clear" removes (F-43, F-67 AC2). The index `item_evictable` answers the
    /// count, which runs on every recorded copy, without reading a row.
    static let candidates = "isPinned = 0 AND isProtected = 0 AND collection = 'history'"
    static let candidateCountSQL = "SELECT COUNT(*) FROM item WHERE \(candidates)"

    /// The reverse of the display order (§4.4 table).
    static func evictionOrder(_ sort: SortOrder) -> String {
        switch sort {
        case .lastCopied: "lastCopiedAt ASC, id ASC"
        case .firstCopied: "firstCopiedAt DESC, id DESC"
        case .copyCount: "copyCount ASC, lastCopiedAt ASC, id ASC"
        }
    }
}

/// Items deleted inside a transaction, and the blob files their representations
/// referenced. The blobs are scrubbed after the transaction commits (ADR-0010).
struct ItemDeletion: Sendable {
    var ids: [ItemID] = []
    var blobNames: [String] = []

    /// Collects the blob names, then deletes the items; representations cascade.
    static func delete(_ ids: [Int64], in database: Database) throws -> ItemDeletion {
        guard !ids.isEmpty else { return ItemDeletion() }
        let blobNames = try String.fetchAll(
            database,
            RepresentationRecord
                .select(RepresentationRecord.Columns.blobName)
                .filter(ids.contains(RepresentationRecord.Columns.itemId))
                .filter(RepresentationRecord.Columns.blobName != nil)
        )
        _ = try ItemRecord.deleteAll(database, keys: ids)
        return ItemDeletion(ids: ids.map(ItemID.init), blobNames: blobNames)
    }
}

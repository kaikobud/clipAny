import ClipShared
import Foundation
import GRDB

public extension HistoryStore {
    /// An item's representations, loaded on demand (F-03 lazy): inline bytes from
    /// SQLite, larger ones from their blob files (ADR-0010).
    func content(for id: ItemID) async throws -> ClipContent {
        let (kind, rows) = try await writer.read { database -> (String?, [RepresentationRecord]) in
            let kind = try String.fetchOne(database, sql: "SELECT kind FROM item WHERE id = ?", arguments: [id.rawValue])
            let rows = try RepresentationRecord
                .filter(RepresentationRecord.Columns.itemId == id.rawValue)
                .order(RepresentationRecord.Columns.pbIndex, RepresentationRecord.Columns.ordinal)
                .fetchAll(database)
            return (kind, rows)
        }
        guard let kind else { throw HistoryStoreError.notFound(id) }
        var representations: [Representation] = []
        representations.reserveCapacity(rows.count)
        for row in rows {
            let data: Data
            if let inline = row.inlineData {
                data = inline
            } else if let blobName = row.blobName {
                data = try await blobs.read(blobName)
            } else {
                continue
            }
            representations.append(Representation(pasteboardItemIndex: row.pbIndex, type: row.type, data: data))
        }
        return ClipContent(id: id, kind: ItemKind(rawValue: kind) ?? .text, representations: representations)
    }
}

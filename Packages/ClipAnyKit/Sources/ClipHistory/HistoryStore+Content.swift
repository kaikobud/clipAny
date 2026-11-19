import ClipShared
import Foundation
import GRDB

public extension HistoryStore {
    /// An item's representations, loaded on demand (F-03 lazy): inline bytes from
    /// SQLite, larger ones from their blob files (ADR-0010). An image's OCR text
    /// comes with it (F-18 AC2).
    func content(for id: ItemID) async throws -> ClipContent {
        let (item, rows) = try await writer.read { database -> ((kind: String, ocrText: String?)?, [RepresentationRecord]) in
            let item = try Row.fetchOne(database, sql: "SELECT kind, ocrText FROM item WHERE id = ?", arguments: [id.rawValue])
                .map { row -> (kind: String, ocrText: String?) in (row["kind"], row["ocrText"]) }
            let rows = try RepresentationRecord
                .filter(RepresentationRecord.Columns.itemId == id.rawValue)
                .order(RepresentationRecord.Columns.pbIndex, RepresentationRecord.Columns.ordinal)
                .fetchAll(database)
            return (item, rows)
        }
        guard let item else { throw HistoryStoreError.notFound(id) }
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
        return ClipContent(id: id, kind: ItemKind(rawValue: item.kind) ?? .text, representations: representations, ocrText: item.ocrText)
    }
}

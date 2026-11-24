import ClipShared
import Foundation
import GRDB

public extension HistoryStore {
    /// F-29 AC2: replaces an item's content with plain text (new representation,
    /// title, search text and hash). If another item already has that text, the edit
    /// is refused with ``HistoryStoreError/duplicateContent(_:)``. The old
    /// representations are scrubbed like a delete.
    func replaceText(_ text: String, for id: ItemID) async throws {
        let hash = ContentHash.text(text)
        let data = Data(text.utf8)
        let replaced = try await writer.write { database -> [String] in
            guard var item = try ItemRecord.fetchOne(database, key: id.rawValue) else { throw HistoryStoreError.notFound(id) }
            let holder = try Int64.fetchOne(
                database,
                sql: "SELECT id FROM item WHERE contentHash = ? AND id <> ?",
                arguments: [hash.bytes, id.rawValue]
            )
            if let holder {
                throw HistoryStoreError.duplicateContent(ItemID(holder))
            }
            let blobNames = try String.fetchAll(
                database,
                sql: "SELECT blobName FROM representation WHERE itemId = ? AND blobName IS NOT NULL",
                arguments: [id.rawValue]
            )
            try database.execute(sql: "DELETE FROM representation WHERE itemId = ?", arguments: [id.rawValue])
            let representation = Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: data)
            let blobs: [Int: String] = [:]
            try Self.insertRepresentations([representation], blobNames: blobs, itemID: id.rawValue, in: database)
            item.kind = ItemKind.text.rawValue
            let line = TitleSanitizer.firstLine(of: text)
            item.title = line.title
            item.hasMoreLines = line.hasMoreLines
            item.searchText = String(text.prefix(NewClip.searchTextLimit))
            item.contentHash = hash.bytes
            item.byteSize = Int64(data.count)
            item.thumbnail = nil
            item.imageWidth = nil
            item.imageHeight = nil
            item.colorHex = nil
            item.fileCount = 0
            item.ocrText = nil
            try item.update(database)
            return blobNames
        }
        await didRemoveContent(blobNames: replaced, removedItems: true)
    }

    /// A text item as item 1, without eviction (seeding and tests; the popup's F-58
    /// path is ``insertManualText(_:at:policy:)``). An identical existing item is
    /// merged instead (and returned).
    func insertManualText(_ text: String, at date: Date) async throws -> ItemID {
        let clip = Self.manualClip(text, at: date)
        let blobNames = try await writeBlobs(for: clip)
        do {
            let upsert = try await writer.write { database in
                try Self.upsert(clip, blobNames: blobNames, in: database)
            }
            if !upsert.storedRepresentations || !upsert.replacedBlobNames.isEmpty {
                let unused = upsert.storedRepresentations ? [] : Array(blobNames.values)
                await didRemoveContent(blobNames: upsert.replacedBlobNames + unused, removedItems: false)
            }
            return ItemID(upsert.id)
        } catch {
            await scrubBlobs(Array(blobNames.values))
            throw error
        }
    }

    /// F-58: the search field's text as a new item, recorded like a copy
    /// (``record(_:policy:)``): merged into an identical item (F-37), large text in
    /// a blob, and the size limit applied in the same transaction (F-35), sparing
    /// the new item.
    func insertManualText(_ text: String, at date: Date, policy: RetentionPolicy) async throws -> RecordOutcome {
        try await record(Self.manualClip(text, at: date), policy: policy)
    }

    /// A plain-text clip of `text`, as a copy of it would be built (search text capped).
    static func manualClip(_ text: String, at date: Date) -> NewClip {
        let line = TitleSanitizer.firstLine(of: text)
        return NewClip(
            kind: .text,
            title: line.title,
            hasMoreLines: line.hasMoreLines,
            searchText: String(text.prefix(NewClip.searchTextLimit)),
            contentHash: .text(text),
            representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data(text.utf8))],
            colorHex: HexColor.code(in: text),
            capturedAt: date
        )
    }
}

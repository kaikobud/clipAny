import ClipShared
import Foundation
import GRDB

extension HistoryStore: ClipRecording {
    /// Inserts `clip`, or merges it into the item with the same content hash, then
    /// evicts per `policy`, all in one write transaction (F-37, F-35, NFR-18).
    ///
    /// On a merge (architecture §4.3): copy count + 1, last copied = capture time,
    /// the source replaced only by a non-nil one, and the representation set
    /// replaced only when the new one has more types (EC-12).
    @discardableResult
    public func record(_ clip: NewClip, policy: RetentionPolicy) async throws -> RecordOutcome {
        let faultHook = recordFaultHook
        let (outcome, doomed) = try await writer.write { database in
            let upsert = try Self.upsert(clip, in: database)
            let eviction = try Eviction.evict(in: database, policy: policy, sparing: upsert.id)
            try faultHook?(database)
            let id = ItemID(upsert.id)
            let outcome: RecordOutcome = upsert.merged
                ? .merged(id, evicted: eviction.ids)
                : .inserted(id, evicted: eviction.ids)
            return (outcome, upsert.replacedBlobNames + eviction.blobNames)
        }
        await didRemoveContent(blobNames: doomed, evicted: !outcome.evicted.isEmpty || !doomed.isEmpty)
        logger.debug("recorded \(clip.kind.rawValue, privacy: .public) item \(outcome.id.rawValue, privacy: .public)")
        return outcome
    }

    /// clipAny's own re-copy: last copied time only (EC-25, I-02).
    public func touch(_ id: ItemID, at date: Date) async throws {
        try await updateItem(id, sql: "UPDATE item SET lastCopiedAt = ? WHERE id = ?", [date.timeIntervalSince1970, id.rawValue])
    }

    /// F-42: a scrubbing delete of one item.
    public func forget(_ id: ItemID) async throws {
        try await removeItems([id.rawValue])
    }

    /// F-18.
    public func setOCRText(_ text: String, for id: ItemID) async throws {
        try await updateItem(id, sql: "UPDATE item SET ocrText = ? WHERE id = ?", [text, id.rawValue])
    }

    /// Evicts down to `policy` without a new item (F-35 AC2: a lowered limit).
    public func applyRetention(_ policy: RetentionPolicy) async throws -> [ItemID] {
        let eviction = try await writer.write { database in
            try Eviction.evict(in: database, policy: policy, sparing: nil)
        }
        await didRemoveContent(blobNames: eviction.blobNames, evicted: !eviction.ids.isEmpty)
        return eviction.ids
    }

    // MARK: Internals

    struct Upsert {
        var id: Int64
        var merged: Bool
        var replacedBlobNames: [String] = []
    }

    static func upsert(_ clip: NewClip, in database: Database) throws -> Upsert {
        let existing = try ItemRecord
            .filter(ItemRecord.Columns.contentHash == clip.contentHash.bytes)
            .fetchOne(database)
        guard var item = existing, let id = item.id else {
            var item = ItemRecord(clip)
            try item.insert(database)
            guard let id = item.id else { throw HistoryStoreError.openFailed("insert returned no row id") }
            try insertRepresentations(clip.representations, itemID: id, in: database)
            return Upsert(id: id, merged: false)
        }

        item.copyCount += 1
        item.lastCopiedAt = clip.capturedAt.timeIntervalSince1970
        if let source = clip.source {
            item.sourceBundleID = source.bundleID
            item.sourceName = source.name
            item.sourceIsRemote = source.isRemoteDevice
        }
        var replaced: [String] = []
        let existingCount = try RepresentationRecord.filter(RepresentationRecord.Columns.itemId == id).fetchCount(database)
        if clip.representations.count > existingCount {
            replaced = try String.fetchAll(
                database,
                RepresentationRecord
                    .select(RepresentationRecord.Columns.blobName)
                    .filter(RepresentationRecord.Columns.itemId == id && RepresentationRecord.Columns.blobName != nil)
            )
            _ = try RepresentationRecord.filter(RepresentationRecord.Columns.itemId == id).deleteAll(database)
            try insertRepresentations(clip.representations, itemID: id, in: database)
            item.byteSize = clip.byteSize
            item.thumbnail = clip.thumbnailPNG ?? item.thumbnail
            item.imageWidth = clip.pixelSize?.width ?? item.imageWidth
            item.imageHeight = clip.pixelSize?.height ?? item.imageHeight
            item.colorHex = clip.colorHex ?? item.colorHex
            item.fileCount = clip.fileCount
        }
        try item.update(database)
        return Upsert(id: id, merged: true, replacedBlobNames: replaced)
    }

    /// Inserts the representations in their original order. `ordinal` is the
    /// position of the type within its pasteboard item.
    static func insertRepresentations(_ representations: [Representation], itemID: Int64, in database: Database) throws {
        var ordinals: [Int: Int] = [:]
        for representation in representations {
            let ordinal = ordinals[representation.pasteboardItemIndex, default: 0]
            ordinals[representation.pasteboardItemIndex] = ordinal + 1
            var record = RepresentationRecord(
                id: nil,
                itemId: itemID,
                pbIndex: representation.pasteboardItemIndex,
                type: representation.type,
                ordinal: ordinal,
                inlineData: representation.data,
                blobName: nil,
                byteSize: Int64(representation.data.count)
            )
            try record.insert(database)
        }
    }

    /// Runs a one-row `UPDATE`; throws ``HistoryStoreError/notFound(_:)`` if no row matched.
    func updateItem(_ id: ItemID, sql: String, _ arguments: StatementArguments) async throws {
        let changed = try await writer.write { database in
            try database.execute(sql: sql, arguments: arguments)
            return database.changesCount
        }
        if changed == 0 {
            throw HistoryStoreError.notFound(id)
        }
    }

    /// Deletes items (representations cascade) in one transaction, then cleans up.
    @discardableResult
    func removeItems(_ ids: [Int64]) async throws -> ItemDeletion {
        let deletion = try await writer.write { database in
            try ItemDeletion.delete(ids, in: database)
        }
        await didRemoveContent(blobNames: deletion.blobNames, evicted: !deletion.ids.isEmpty)
        return deletion
    }

    /// Runs after a committed transaction that removed content.
    func didRemoveContent(blobNames _: [String], evicted _: Bool) async {
        // TODO(T-014): scrub the blob files of removed representations.
        // TODO(T-015): schedule the debounced WAL checkpoint.
    }
}

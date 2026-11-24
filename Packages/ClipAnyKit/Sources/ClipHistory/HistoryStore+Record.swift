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
    ///
    /// Nothing is stored, changed or evicted when it throws; a full disk throws
    /// ``HistoryStoreError/diskFull`` (EC-34).
    @discardableResult
    public func record(_ clip: NewClip, policy: RetentionPolicy) async throws -> RecordOutcome {
        // Large representations become blob files before the transaction that
        // references them (ADR-0010).
        let blobNames: [Int: String]
        do {
            blobNames = try await writeBlobs(for: clip)
        } catch {
            throw await diskFullOr(error)
        }
        let faultHook = recordFaultHook
        let result: (RecordOutcome, [String])
        do {
            result = try await writer.write { database in
                let upsert = try Self.upsert(clip, blobNames: blobNames, in: database)
                let eviction = try Eviction.evict(in: database, policy: policy, sparing: upsert.id)
                try faultHook?(database)
                let id = ItemID(upsert.id)
                let outcome: RecordOutcome = upsert.merged
                    ? .merged(id, evicted: eviction.ids)
                    : .inserted(id, evicted: eviction.ids)
                // Blobs written for representations that were not stored are scrubbed too.
                let unused = upsert.storedRepresentations ? [] : Array(blobNames.values)
                return (outcome, upsert.replacedBlobNames + eviction.blobNames + unused)
            }
        } catch {
            let failure = await diskFullOr(error)
            await scrubBlobs(Array(blobNames.values))
            throw failure
        }
        let (outcome, doomed) = result
        await didRemoveContent(blobNames: doomed, removedItems: !outcome.evicted.isEmpty)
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
        await didRemoveContent(blobNames: eviction.blobNames, removedItems: !eviction.ids.isEmpty)
        return eviction.ids
    }

    // MARK: Internals

    struct Upsert {
        var id: Int64
        var merged: Bool
        /// Whether `clip`'s representations were written (insert, or a richer merge).
        var storedRepresentations: Bool
        var replacedBlobNames: [String] = []
    }

    /// Writes every representation above the inline limit to a blob file; returns
    /// the blob names by index in `clip.representations`.
    func writeBlobs(for clip: NewClip) async throws -> [Int: String] {
        var names: [Int: String] = [:]
        do {
            let large = clip.representations.indices.filter { clip.representations[$0].data.count > BlobStore.inlineLimit }
            for index in large {
                names[index] = try await blobs.write(clip.representations[index].data)
            }
        } catch {
            await scrubBlobs(Array(names.values))
            throw error
        }
        return names
    }

    static func upsert(_ clip: NewClip, blobNames: [Int: String], in database: Database) throws -> Upsert {
        let existing = try ItemRecord
            .filter(ItemRecord.Columns.contentHash == clip.contentHash.bytes)
            .fetchOne(database)
        guard var item = existing, let id = item.id else {
            var item = ItemRecord(clip)
            try item.insert(database)
            guard let id = item.id else { throw HistoryStoreError.openFailed("insert returned no row id") }
            try insertRepresentations(clip.representations, blobNames: blobNames, itemID: id, in: database)
            return Upsert(id: id, merged: false, storedRepresentations: true)
        }

        item.copyCount += 1
        item.lastCopiedAt = clip.capturedAt.timeIntervalSince1970
        if let source = clip.source {
            item.sourceBundleID = source.bundleID
            item.sourceName = source.name
            item.sourceIsRemote = source.isRemoteDevice
        }
        var replaced: [String] = []
        var stored = false
        let existingCount = try RepresentationRecord.filter(RepresentationRecord.Columns.itemId == id).fetchCount(database)
        if clip.representations.count > existingCount {
            replaced = try String.fetchAll(
                database,
                RepresentationRecord
                    .select(RepresentationRecord.Columns.blobName)
                    .filter(RepresentationRecord.Columns.itemId == id && RepresentationRecord.Columns.blobName != nil)
            )
            _ = try RepresentationRecord.filter(RepresentationRecord.Columns.itemId == id).deleteAll(database)
            try insertRepresentations(clip.representations, blobNames: blobNames, itemID: id, in: database)
            stored = true
            item.byteSize = clip.byteSize
            item.thumbnail = clip.thumbnailPNG ?? item.thumbnail
            item.imageWidth = clip.pixelSize?.width ?? item.imageWidth
            item.imageHeight = clip.pixelSize?.height ?? item.imageHeight
            item.colorHex = clip.colorHex ?? item.colorHex
            item.fileCount = clip.fileCount
        }
        try item.update(database)
        return Upsert(id: id, merged: true, storedRepresentations: stored, replacedBlobNames: replaced)
    }

    /// Inserts the representations in their original order. `ordinal` is the
    /// position of the type within its pasteboard item. A representation with a
    /// blob name is stored by reference, the others inline.
    static func insertRepresentations(
        _ representations: [Representation],
        blobNames: [Int: String],
        itemID: Int64,
        in database: Database
    ) throws {
        var ordinals: [Int: Int] = [:]
        for (index, representation) in representations.enumerated() {
            let blobName = blobNames[index]
            let ordinal = ordinals[representation.pasteboardItemIndex, default: 0]
            ordinals[representation.pasteboardItemIndex] = ordinal + 1
            var record = RepresentationRecord(
                id: nil,
                itemId: itemID,
                pbIndex: representation.pasteboardItemIndex,
                type: representation.type,
                ordinal: ordinal,
                inlineData: blobName == nil ? representation.data : nil,
                blobName: blobName,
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
        await didRemoveContent(blobNames: deletion.blobNames, removedItems: !deletion.ids.isEmpty)
        return deletion
    }

    /// Runs after a committed transaction that removed content: scrubs the blob
    /// files the removed representations referenced (ADR-0010)
    /// and schedules the debounced WAL checkpoint (ADR-0001).
    func didRemoveContent(blobNames: [String], removedItems: Bool) async {
        await scrubBlobs(blobNames)
        if removedItems || !blobNames.isEmpty {
            await checkpoints?.schedule()
        }
    }

    /// Scrubs blob files; failures are logged (a later orphan sweep retries them).
    func scrubBlobs(_ names: [String]) async {
        for name in names {
            do {
                try await blobs.scrub(name)
            } catch {
                logger.error("blob scrub failed: \(String(describing: error), privacy: .public)")
            }
        }
    }
}

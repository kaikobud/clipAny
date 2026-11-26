import ClipShared
import Foundation
import GRDB

// MARK: Import (F-62)

public extension HistoryStore {
    /// F-62 AC2, AC3: imports an export. The whole file is checked first; then every
    /// new item is inserted in one transaction, all or nothing. An item whose content
    /// is already stored (F-37), or repeated in the file, is skipped. Pins keep their
    /// order after the existing pins; a key another pin holds is dropped. Expiry isn't
    /// part of the format. "More lines" (F-50 AC2) is worked out again from the text.
    @discardableResult
    func importData(_ data: Data) async throws -> HistoryImportSummary {
        let file = try Self.decodeExport(data)
        var seen: Set<Data> = []
        var candidates: [ImportCandidate] = []
        for (offset, item) in file.items.enumerated() {
            let candidate = try ImportCandidate(item, number: offset + 1)
            if seen.insert(candidate.clip.contentHash.bytes).inserted {
                candidates.append(candidate)
            }
        }

        var blobNames: [[Int: String]] = []
        do {
            for candidate in candidates {
                try await blobNames.append(writeBlobs(for: candidate.clip))
            }
        } catch {
            await scrubBlobs(blobNames.flatMap(\.values))
            throw error
        }
        let written = blobNames
        let checked = candidates
        let outcome: (inserted: Int, unused: [String])
        do {
            outcome = try await writer.write { database in
                try Self.insert(checked, blobNames: written, in: database)
            }
        } catch {
            await scrubBlobs(written.flatMap(\.values))
            throw error
        }
        await scrubBlobs(outcome.unused)
        // Skipped: already stored, or repeated in the file.
        return HistoryImportSummary(imported: outcome.inserted, skipped: file.items.count - outcome.inserted)
    }

    internal static func decodeExport(_ data: Data) throws -> ExportFile {
        guard let file = try? JSONDecoder().decode(ExportFile.self, from: data), file.format == ExportFile.formatName else {
            throw HistoryImportError.notAnExport
        }
        guard file.version <= ExportFile.currentVersion else { throw HistoryImportError.unsupportedVersion(file.version) }
        guard file.version >= 1 else { throw HistoryImportError.notAnExport }
        return file
    }

    private static func insert(
        _ candidates: [ImportCandidate],
        blobNames: [[Int: String]],
        in database: Database
    ) throws -> (inserted: Int, unused: [String]) {
        var takenKeys = try Set(String.fetchAll(database, sql: "SELECT pinKey FROM item WHERE pinKey IS NOT NULL"))
        let pinBase = try Int.fetchOne(database, sql: "SELECT COALESCE(MAX(pinOrder), -1) + 1 FROM item WHERE isPinned = 1") ?? 0
        let pinRanks = Dictionary(uniqueKeysWithValues: candidates.filter(\.isPinned).sorted { ($0.pinOrder ?? 0) < ($1.pinOrder ?? 0) }
            .enumerated().map { ($0.element.clip.contentHash.bytes, $0.offset) })
        var inserted = 0
        var unused: [String] = []
        for (candidate, names) in zip(candidates, blobNames) {
            let exists = try ItemRecord.filter(ItemRecord.Columns.contentHash == candidate.clip.contentHash.bytes).fetchCount(database) > 0
            if exists {
                unused += names.values
                continue
            }
            var record = ItemRecord(candidate.clip)
            candidate.apply(to: &record)
            if candidate.isPinned {
                record.isPinned = true
                record.pinOrder = pinBase + (pinRanks[candidate.clip.contentHash.bytes] ?? 0)
                if let key = candidate.pinKey, takenKeys.insert(key.rawValue).inserted {
                    record.pinKey = key.rawValue
                }
            }
            try record.insert(database)
            guard let id = record.id else { throw HistoryStoreError.openFailed("insert returned no row id") }
            try insertRepresentations(candidate.clip.representations, blobNames: names, itemID: id, in: database)
            inserted += 1
        }
        return (inserted, unused)
    }
}

extension HistoryStore: HistoryTransferring {}

/// One checked item of an export, ready to insert.
struct ImportCandidate: Sendable {
    let clip: NewClip
    let customTitle: String?
    let firstCopiedAt: Double
    let lastCopiedAt: Double
    let copyCount: Int
    let isPinned: Bool
    let pinKey: PinKey?
    let pinOrder: Int?
    let collection: ItemCollection
    let isProtected: Bool
    let ocrText: String?

    /// Checks `item` (number `number`, from 1) and throws ``HistoryImportError/invalidItem(_:_:)``.
    init(_ item: ExportItem, number: Int) throws {
        func invalid(_ reason: String) -> HistoryImportError {
            .invalidItem(number, reason)
        }
        guard let kind = ItemKind(rawValue: item.kind) else { throw invalid("kind \(item.kind)") }
        guard let collection = ItemCollection(rawValue: item.collection) else { throw invalid("collection \(item.collection)") }
        guard let hash = ContentHash(hex: item.contentHash) else { throw invalid("content hash") }
        guard !item.types.isEmpty else { throw invalid("no content") }
        let representations = try item.types.map { type -> Representation in
            guard !type.type.isEmpty, type.item >= 0,
                  let data = Data(base64Encoded: type.base64) else { throw invalid("content of \(type.type)") }
            return Representation(pasteboardItemIndex: type.item, type: type.type, data: data)
        }
        guard item.copyCount >= 1, item.firstCopiedAt.isFinite, item.lastCopiedAt.isFinite else { throw invalid("counts or dates") }
        let pinKey = try item.pinKey.map { raw -> PinKey in
            guard let key = PinKey(rawValue: raw) else { throw invalid("pin key \(raw)") }
            return key
        }
        let thumbnail = try item.thumbnail.map { text -> Data in
            guard let data = Data(base64Encoded: text) else { throw invalid("thumbnail") }
            return data
        }
        let isText = kind == .text || kind == .richText
        clip = NewClip(
            kind: kind,
            title: item.title,
            hasMoreLines: isText && TitleSanitizer.firstLine(of: item.searchText).hasMoreLines,
            searchText: String(item.searchText.prefix(NewClip.searchTextLimit)),
            contentHash: hash,
            representations: representations,
            source: item.source.map { AppIdentity(bundleID: $0.bundleID, name: $0.name, isRemoteDevice: $0.isRemoteDevice) },
            thumbnailPNG: thumbnail,
            pixelSize: item.imageWidth.flatMap { width in item.imageHeight.map { PixelSize(width: width, height: $0) } },
            colorHex: item.colorHex,
            fileCount: max(item.fileCount, 0),
            capturedAt: Date(timeIntervalSince1970: item.lastCopiedAt)
        )
        customTitle = item.customTitle
        firstCopiedAt = item.firstCopiedAt
        lastCopiedAt = item.lastCopiedAt
        copyCount = item.copyCount
        // A snippet is never pinned (F-64).
        isPinned = item.pinned && collection == .history
        self.pinKey = isPinned ? pinKey : nil
        pinOrder = item.pinOrder
        self.collection = collection
        isProtected = item.isProtected
        ocrText = item.ocrText
    }

    /// The fields a copy doesn't carry; the pin is set by the importer.
    func apply(to record: inout ItemRecord) {
        record.customTitle = customTitle
        record.firstCopiedAt = firstCopiedAt
        record.lastCopiedAt = lastCopiedAt
        record.copyCount = copyCount
        record.collection = collection.rawValue
        record.isProtected = isProtected
        record.ocrText = ocrText
    }
}

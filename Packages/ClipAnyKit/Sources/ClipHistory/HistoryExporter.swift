import ClipShared
import Foundation
import GRDB

// MARK: Export (F-62)

public extension HistoryStore {
    /// F-62 AC1: every item, in the order stored, as a version-1 export (``ExportFile``),
    /// UTF-8 JSON. Read one item at a time; large content comes from its blob.
    func exportData() async throws -> Data {
        let records = try await writer.read { database in
            try ItemRecord.order(ItemRecord.Columns.id).fetchAll(database)
        }
        var items: [ExportItem] = []
        items.reserveCapacity(records.count)
        for record in records {
            guard let id = record.id else { continue }
            let content = try await content(for: ItemID(id))
            items.append(ExportItem(record, content: content))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(ExportFile(format: ExportFile.formatName, version: ExportFile.currentVersion, items: items))
    }

    /// Writes an export to `url` with mode 0600 (owner only), replacing a file that is
    /// there. clipAny never scrubs it afterwards: the user owns that file (the UI says so).
    static func writeExport(_ data: Data, to url: URL) throws {
        let path = url.path
        let manager = FileManager.default
        if !manager.fileExists(atPath: path) {
            guard manager.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: path])
            }
        }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: data)
    }
}

extension ExportItem {
    init(_ record: ItemRecord, content: ClipContent) {
        self.init(
            kind: record.kind,
            title: record.title,
            customTitle: record.customTitle,
            contentHash: ContentHash(bytes: record.contentHash).hex,
            types: content.representations.map {
                ExportRepresentation(item: $0.pasteboardItemIndex, type: $0.type, base64: $0.data.base64EncodedString())
            },
            firstCopiedAt: record.firstCopiedAt,
            lastCopiedAt: record.lastCopiedAt,
            copyCount: record.copyCount,
            pinned: record.isPinned,
            pinKey: record.pinKey,
            pinOrder: record.pinOrder,
            collection: record.collection,
            isProtected: record.isProtected,
            source: record.sourceName.map {
                ExportSource(bundleID: record.sourceBundleID, name: $0, isRemoteDevice: record.sourceIsRemote)
            },
            searchText: record.searchText,
            ocrText: record.ocrText,
            colorHex: record.colorHex,
            fileCount: record.fileCount,
            imageWidth: record.imageWidth,
            imageHeight: record.imageHeight,
            thumbnail: record.thumbnail?.base64EncodedString()
        )
    }
}

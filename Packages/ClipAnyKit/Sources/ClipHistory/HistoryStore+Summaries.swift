import ClipShared
import Foundation
import GRDB

public extension HistoryStore {
    /// Pins first (by pin order), then unpinned items in `sort` order (§4.5), then the
    /// snippets by title (F-64; the popup shows them on their own, ⌘0).
    /// Representation bytes, `searchText` and `ocrText` are never selected (NFR-19).
    func summaries(sort: ClipShared.SortOrder) async throws -> [ClipSummary] {
        try await writer.read { database in
            try SummaryQuery.fetchAll(database, sort: sort)
        }
    }
}

/// The list query (architecture §4.5).
enum SummaryQuery {
    /// Only what a row needs; no `searchText`, `ocrText` or representation columns.
    static let columns = """
    id, kind, title, customTitle, isPinned, pinKey, pinOrder, copyCount, firstCopiedAt, lastCopiedAt,
    sourceBundleID, sourceName, sourceIsRemote, byteSize, imageWidth, imageHeight, thumbnail, colorHex, fileCount,
    expiresAt, isProtected, collection, hasMoreLines
    """

    static func displayOrder(_ sort: ClipShared.SortOrder) -> String {
        switch sort {
        case .lastCopied: "lastCopiedAt DESC, id DESC"
        case .firstCopied: "firstCopiedAt ASC, id ASC"
        case .copyCount: "copyCount DESC, lastCopiedAt DESC, id DESC"
        }
    }

    static func fetchAll(_ database: Database, sort: ClipShared.SortOrder) throws -> [ClipSummary] {
        try fetchPinned(database) + fetchUnpinned(database, sort: sort) + fetchSnippets(database)
    }

    /// The history's items: everything but snippets (F-64).
    static let history = "collection = 'history'"

    /// F-64: the snippets, by the title they show (case-insensitive), then by id.
    static func fetchSnippets(_ database: Database) throws -> [ClipSummary] {
        try Row.fetchAll(
            database,
            sql: "SELECT \(columns) FROM item WHERE collection = 'snippet' ORDER BY COALESCE(customTitle, title) COLLATE NOCASE, id"
        ).map(summary(from:))
    }

    static func fetchPinned(_ database: Database, limit: Int = -1, offset: Int = 0) throws -> [ClipSummary] {
        try Row.fetchAll(
            database,
            sql: "SELECT \(columns) FROM item WHERE isPinned = 1 AND \(history) ORDER BY pinOrder, id LIMIT ? OFFSET ?",
            arguments: [limit, offset]
        ).map(summary(from:))
    }

    static func fetchUnpinned(
        _ database: Database,
        sort: ClipShared.SortOrder,
        limit: Int = -1,
        offset: Int = 0
    ) throws -> [ClipSummary] {
        try Row.fetchAll(
            database,
            sql: "SELECT \(columns) FROM item WHERE isPinned = 0 AND \(history) ORDER BY \(displayOrder(sort)) LIMIT ? OFFSET ?",
            arguments: [limit, offset]
        ).map(summary(from:))
    }

    static func summary(from row: Row) -> ClipSummary {
        let sourceName: String? = row["sourceName"]
        let width: Int? = row["imageWidth"]
        let height: Int? = row["imageHeight"]
        let pinKey: String? = row["pinKey"]
        let expiresAt: Double? = row["expiresAt"]
        return ClipSummary(
            id: ItemID(row["id"]),
            kind: ItemKind(rawValue: row["kind"]) ?? .text,
            title: row["title"],
            customTitle: row["customTitle"],
            isPinned: row["isPinned"],
            pinKey: pinKey.flatMap(PinKey.init(rawValue:)),
            pinOrder: row["pinOrder"],
            copyCount: row["copyCount"],
            firstCopiedAt: Date(timeIntervalSince1970: row["firstCopiedAt"]),
            lastCopiedAt: Date(timeIntervalSince1970: row["lastCopiedAt"]),
            source: sourceName.map { AppIdentity(bundleID: row["sourceBundleID"], name: $0, isRemoteDevice: row["sourceIsRemote"]) },
            thumbnailPNG: row["thumbnail"],
            pixelSize: width.flatMap { width in height.map { PixelSize(width: width, height: $0) } },
            byteSize: row["byteSize"],
            colorHex: row["colorHex"],
            fileCount: row["fileCount"],
            isProtected: row["isProtected"],
            collection: ItemCollection(rawValue: row["collection"]) ?? .history,
            expiresAt: expiresAt.map(Date.init(timeIntervalSince1970:)),
            hasMoreLines: row["hasMoreLines"]
        )
    }
}
